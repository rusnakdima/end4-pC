#!/usr/bin/env bash
# Contract tests for the GUI credential helpers. tpm2 tools, chpasswd and the
# verifier destination are all faked; no real credential is changed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIN_HELPER="$ROOT/scripts/tpm-pin/set-pin-helper.sh"
PASS_HELPER="$ROOT/scripts/tpm-pin/set-password-helper.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "$PIN_HELPER" && -x "$PASS_HELPER" ]] || fail "helpers are missing or not executable"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
BIN="$TMP/bin"
mkdir -p "$BIN" "$TMP/pinroot"

cat >"$BIN/tpm2_createprimary" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do [[ "$1" == -c ]] && : >"$2"; shift; done
EOF
cat >"$BIN/tpm2_create" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    case "$1" in -u|-r) : >"$2"; shift 2 ;; *) shift ;; esac
done
EOF
cat >"$BIN/tpm2_load" <<'EOF'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do [[ "$1" == -c ]] && : >"$2"; shift; done
EOF
cat >"$BIN/tpm2_unseal" <<'EOF'
#!/usr/bin/env bash
IFS= read -r pin || true
[[ "$pin" == "1234" ]]
EOF
cat >"$BIN/chpasswd" <<'EOF'
#!/usr/bin/env bash
IFS= read -r line
printf '%s\n' "$line" > "$CHPASSWD_OUT"
EOF
chmod +x "$BIN"/*

ENV=(PATH="$BIN:/usr/bin:/bin" END4PC_TPM_PIN_ROOT="$TMP/pinroot" END4PC_VERIFY_DEST="$TMP/verify")

# Reject a new PIN that is too short.
END4PC_NEW_PIN=123 env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && fail "short PIN was accepted"

# With an existing object, a wrong current PIN must be rejected.
mkdir -p "$TMP/pinroot/dmitriy"
: >"$TMP/pinroot/dmitriy/seal.pub"; : >"$TMP/pinroot/dmitriy/seal.priv"
chmod 600 "$TMP/pinroot/dmitriy"/*
END4PC_CURRENT_PIN=9999 END4PC_NEW_PIN=5678 env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "wrong current PIN was accepted"
# /usr/local/bin/end4pc-set-pin has no verify.sh beside it: the helper must
# work from its installed path and leave verifier provisioning to install.sh.
INSTALLED="$TMP/installed"
mkdir -p "$INSTALLED"
cp "$PIN_HELPER" "$INSTALLED/end4pc-set-pin"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/verify"
chmod +x "$TMP/verify"
END4PC_CURRENT_PIN=1234 END4PC_NEW_PIN=5678 env "${ENV[@]}" \
    "$INSTALLED/end4pc-set-pin" dmitriy >"$TMP/out" 2>&1 || \
    fail "PIN change failed from the installed helper path: $(cat "$TMP/out")"
[[ "$(stat -c '%a' "$TMP/pinroot/dmitriy/seal.pub")" == "600" ]] || fail "new seal is not 0600"

# The GUI authorizes a PIN change by verifying the ACCOUNT PASSWORD first, so
# the helper is told (via the flag) that it must not re-check the old PIN.
# A wrong or absent current PIN must then be accepted, but a bad new PIN must
# still be rejected and the seal must keep its mode and user ownership.
END4PC_VERIFIED_BY_PASSWORD=1 END4PC_CURRENT_PIN=9999 END4PC_NEW_PIN=5678 \
    env "${ENV[@]}" "$PIN_HELPER" dmitriy >"$TMP/out" 2>&1 || \
    fail "password-verified helper rejected a wrong current PIN: $(cat "$TMP/out")"
END4PC_VERIFIED_BY_PASSWORD=1 END4PC_NEW_PIN=5678 \
    env "${ENV[@]}" "$PIN_HELPER" dmitriy >"$TMP/out" 2>&1 || \
    fail "password-verified helper rejected an absent current PIN: $(cat "$TMP/out")"
END4PC_VERIFIED_BY_PASSWORD=1 END4PC_NEW_PIN=123 \
    env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "password-verified helper accepted a short new PIN"
END4PC_NEW_PIN=5678 env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "helper accepted an absent current PIN without the password flag"
[[ "$(stat -c '%a' "$TMP/pinroot/dmitriy/seal.pub")" == "600" ]] || \
    fail "password-verified change did not keep the seal mode 0600"
[[ "$(stat -c '%u' "$TMP/pinroot/dmitriy/seal.pub")" == "$(id -u dmitriy)" ]] || \
    fail "password-verified change did not keep the seal owned by the user"

# Password helper hands user:password to chpasswd, with no argument exposure.
CHPASSWD_OUT="$TMP/chpasswd.txt" END4PC_NEW_PASSWORD='new secret' \
    PATH="$BIN:/usr/bin:/bin" "$PASS_HELPER" dmitriy >/dev/null 2>&1 || fail "password helper failed"
[[ "$(cat "$TMP/chpasswd.txt")" == 'dmitriy:new secret' ]] || fail "chpasswd input is wrong"

grep -q 'PAM_USER' "$ROOT/scripts/tpm-pin/verify.sh" || fail "verifier does not scope PIN storage per user"

# WindowDialog has no closing signal; adding onClosing blanks the Settings page.
if grep -q 'onClosing' "$ROOT/modules/common/widgets/CredentialsDialog.qml"; then
    fail "credentials dialog still uses WindowDialog's non-existent onClosing"
fi
DLG="$ROOT/modules/common/widgets/CredentialsDialog.qml"
grep -q 'WindowDialog {' "$DLG" || fail "credentials dialog is not a WindowDialog"
# Two-step flow: current secret is verified before the new-secret fields appear.
grep -q 'property bool verified: false' "$DLG" || fail "dialog has no verification step"
grep -q 'visible: !root.verified' "$DLG" || fail "current-secret step is not gated"
grep -q 'visible: root.verified' "$DLG" || fail "new-secret step is not gated"
# Escape / outside-click must actually close the dialog.
grep -q 'onDismiss: root.done()' "$DLG" || fail "dialog cannot be dismissed"
# Keep the form flat: nested ColumnLayouts previously hid the action buttons.
if grep -q 'ColumnLayout {' "$DLG"; then
    fail "credentials form uses nested layouts that can hide buttons"
fi
# Labelled fields with eye toggles, not bare text inputs.
[[ "$(grep -c 'PasswordField {' "$DLG")" -ge 3 ]] || fail "fields lack PasswordField eye toggles"
[[ "$(grep -c 'StyledText {' "$DLG")" -ge 3 ]] || fail "fields lack visible labels"

# Both choices authorize with the ACCOUNT PASSWORD (PAM service "login").
# The old PIN/PAM verification path must be gone entirely: no pin.conf, no
# PIN-specific error, and the current field must never be sent to the helper.
if grep -q 'pinPam' "$DLG"; then
    fail "credentials dialog still has a PIN-specific PAM verification path"
fi
if grep -q 'pin.conf' "$DLG"; then
    fail "credentials dialog still references the PIN PAM config"
fi
if grep -q 'Current PIN is incorrect' "$DLG"; then
    fail "credentials dialog still reports a PIN-specific verification error"
fi
if grep -q 'END4PC_CURRENT_PIN' "$DLG"; then
    fail "credentials dialog still sends the current field to the PIN helper"
fi
grep -q 'verifyPam.start()' "$DLG" || \
    fail "dialog does not verify via the account password PAM"
[[ "$(grep -c 'PamContext {' "$DLG")" -eq 1 ]] || \
    fail "dialog has more than one PAM verification path"
grep -q 'END4PC_VERIFIED_BY_PASSWORD' "$DLG" || \
    fail "PIN helper call is not marked as password-verified"
python3 - "$DLG" <<'PY' || fail "step 1 does not always prompt for the current password"
import sys
lines = open(sys.argv[1]).read().splitlines()
for needle in ('Current password', 'Enter your current password'):
    hits = [ln.strip() for ln in lines if needle in ln]
    assert hits, f"missing {needle!r}"
    for ln in hits:
        assert 'root.mode' not in ln, f"{needle!r} is mode-dependent: {ln}"
PY

# The dialog must actually render every control. Title and paragraph bindings
# must be applied (not left at the WindowDialog placeholders), buttons must be
# visible rather than hidden by a nested layout, and step 2 must keep its
# mode-specific labels and placeholders. Children are direct WindowDialog
# children so the default alias puts them in its ColumnLayout.
grep -q 'WindowDialogTitle {' "$DLG" || fail "credentials dialog has no title"
grep -q 'WindowDialogParagraph {' "$DLG" || fail "credentials dialog has no step paragraph"
if grep -Eq '"Dialog Title"|"Some body content"' "$DLG"; then
    fail "title/paragraph still show WindowDialog placeholder text"
fi
grep -q 'text: "close"' "$DLG" || fail "credentials dialog has no close (X) button"
grep -q 'Translation.tr("Verify")' "$DLG" || fail "credentials dialog has no Verify button"
grep -q 'Translation.tr("Cancel")' "$DLG" || fail "credentials dialog has no Cancel button"
grep -q 'visible: root.errorText !== ""' "$DLG" || fail "credentials dialog has no inline error"
grep -q 'New PIN (4+ digits)' "$DLG" || fail "PIN step-2 label is missing"
grep -q 'Enter new PIN' "$DLG" || fail "PIN step-2 placeholder is missing"
grep -q 'New password' "$DLG" || fail "password step-2 label is missing"
grep -q 'Enter new password' "$DLG" || fail "password step-2 placeholder is missing"

# WindowDialog fills its parent, so the Loader must fill the settings page.
python3 - "$ROOT/modules/ii/settings/pages/PrivacySecurityConfig.qml" <<'PY' || fail "credentials dialog Loader is not anchored to the page"
import sys
line = open(sys.argv[1]).read().split("Loader {")[-1]
assert "anchors.fill: parent" in line.split("}")[0]
PY

# sudo resets the environment by default, so secrets passed via Process.exec
# must be preserved explicitly or the helper exits with empty credentials.
grep -q '"sudo", "-n", "-E"' "$DLG" || \
    fail "credentials dialog does not preserve helper env through sudo"
grep -q 'SETENV: NOPASSWD: .*pin_helper' "$ROOT/install.sh" || \
    fail "installer does not allow env preservation for the PIN helper"
grep -q 'SETENV: NOPASSWD: .*pass_helper' "$ROOT/install.sh" || \
    fail "installer does not allow env preservation for the password helper"

# Translation and SystemInfo are singletons from qs.services. Without the
# import every label/placeholder/button text is empty and the helper receives
# an empty username (the dialog looks buttonless and the change never runs).
grep -q '^import qs\.services$' "$DLG" || \
    fail "credentials dialog does not import qs.services"

# Cancel and the step action (Verify / Change) must sit in the same button row.
python3 - "$DLG" <<'PY' || fail "action and Cancel buttons are not in one row"
import sys
s = open(sys.argv[1]).read()
start = s.index("WindowDialogButtonRow {")
depth = 0
end = None
for j in range(start + s[start:].index("{"), len(s)):
    if s[j] == "{":
        depth += 1
    elif s[j] == "}":
        depth -= 1
        if depth == 0:
            end = j + 1
            break
assert end, "unclosed WindowDialogButtonRow"
block = s[start:end]
assert 'Translation.tr("Cancel")' in block, "Cancel is outside the button row"
assert 'Translation.tr("Verify")' in block, "Verify is outside the button row"
assert 'Translation.tr("Change")' in block, "Change is outside the button row"
PY

echo "PASS: credential helpers contract"
