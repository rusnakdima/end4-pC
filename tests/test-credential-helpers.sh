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

ENV=(PATH="$BIN:/usr/bin:/bin" SUDO_USER=dmitriy END4PC_TPM_PIN_ROOT="$TMP/pinroot")

# Secrets are read from stdin, never from the environment or argv.
grep -q '^#!/bin/bash -p$' "$PIN_HELPER" || fail "PIN helper is not bash -p"
grep -q '^#!/bin/bash -p$' "$PASS_HELPER" || fail "password helper is not bash -p"

# The helper may only act on the sudo caller; targeting another account fails
# before any TPM operation.
printf '5678\n\n\n' | env "${ENV[@]}" "$PIN_HELPER" root >/dev/null 2>&1 && \
    fail "PIN helper allowed targeting another account (root)"
printf '5678\n\n\n' | env PATH="$BIN:/usr/bin:/bin" END4PC_TPM_PIN_ROOT="$TMP/pinroot" \
    "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "PIN helper ran without SUDO_USER"

# Reject a new PIN that is too short.
printf '123\n\n\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && fail "short PIN was accepted"

# With an existing object, a wrong current PIN must be rejected.
mkdir -p "$TMP/pinroot/dmitriy"
: >"$TMP/pinroot/dmitriy/seal.pub"; : >"$TMP/pinroot/dmitriy/seal.priv"
chmod 600 "$TMP/pinroot/dmitriy"/*
printf '5678\n9999\n\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "wrong current PIN was accepted"
# Environment-only secrets must not be accepted any more.
END4PC_CURRENT_PIN=1234 END4PC_NEW_PIN=5678 env "${ENV[@]}" "$PIN_HELPER" dmitriy </dev/null >/dev/null 2>&1 && \
    fail "PIN helper accepted secrets from the environment"
# /usr/local/bin/end4pc-set-pin has no verify.sh beside it: the helper must
# work from its installed path and leave verifier provisioning to install.sh.
INSTALLED="$TMP/installed"
mkdir -p "$INSTALLED"
cp "$PIN_HELPER" "$INSTALLED/end4pc-set-pin"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/verify"
chmod +x "$TMP/verify"
printf '5678\n1234\n\n' | env "${ENV[@]}" \
    "$INSTALLED/end4pc-set-pin" dmitriy >"$TMP/out" 2>&1 || \
    fail "PIN change failed from the installed helper path: $(cat "$TMP/out")"
[[ "$(stat -c '%a' "$TMP/pinroot/dmitriy/seal.pub")" == "600" ]] || fail "new seal is not 0600"

# The GUI authorizes a PIN change by verifying the ACCOUNT PASSWORD first, so
# the GUI sends the verified marker on stdin (line 3) and the helper must not
# re-check the old PIN. A wrong or absent current PIN must then be accepted,
# but a bad new PIN must still be rejected and the seal must keep its mode and
# user ownership.
printf '5678\n9999\n1\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >"$TMP/out" 2>&1 || \
    fail "password-verified helper rejected a wrong current PIN: $(cat "$TMP/out")"
printf '5678\n\n1\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >"$TMP/out" 2>&1 || \
    fail "password-verified helper rejected an absent current PIN: $(cat "$TMP/out")"
printf '123\n\n1\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "password-verified helper accepted a short new PIN"
printf '5678\n\n\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "helper accepted an absent current PIN without the password flag"
printf '5678\n1234\n1\nextra\n' | env "${ENV[@]}" "$PIN_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "PIN helper accepted extra stdin lines"
[[ "$(stat -c '%a' "$TMP/pinroot/dmitriy/seal.pub")" == "600" ]] || \
    fail "password-verified change did not keep the seal mode 0600"
[[ "$(stat -c '%u' "$TMP/pinroot/dmitriy/seal.pub")" == "$(id -u dmitriy)" ]] || \
    fail "password-verified change did not keep the seal owned by the user"

# Password helper hands user:password to chpasswd, with no argument exposure.
printf 'new secret\n' | env CHPASSWD_OUT="$TMP/chpasswd.txt" SUDO_USER=dmitriy \
    PATH="$BIN:/usr/bin:/bin" "$PASS_HELPER" dmitriy >/dev/null 2>&1 || fail "password helper failed"
[[ "$(cat "$TMP/chpasswd.txt")" == 'dmitriy:new secret' ]] || fail "chpasswd input is wrong"

# It must refuse any target other than the sudo caller, and never call chpasswd.
rm -f "$TMP/chpasswd.txt"
printf 'evil\n' | env CHPASSWD_OUT="$TMP/chpasswd.txt" SUDO_USER=dmitriy \
    PATH="$BIN:/usr/bin:/bin" "$PASS_HELPER" root >/dev/null 2>&1 && \
    fail "password helper allowed targeting another account (root)"
[[ ! -e "$TMP/chpasswd.txt" ]] || fail "password helper called chpasswd for another account"
printf 'secret\n' | env PATH="$BIN:/usr/bin:/bin" "$PASS_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "password helper ran without SUDO_USER"

# No environment secrets, and no newline injection into chpasswd.
END4PC_NEW_PASSWORD='secret' env PATH="$BIN:/usr/bin:/bin" SUDO_USER=dmitriy \
    "$PASS_HELPER" dmitriy </dev/null >/dev/null 2>&1 && \
    fail "password helper accepted a password from the environment"
rm -f "$TMP/chpasswd.txt"
printf 'evil\nroot:hacked\n' | env CHPASSWD_OUT="$TMP/chpasswd.txt" SUDO_USER=dmitriy \
    PATH="$BIN:/usr/bin:/bin" "$PASS_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "password helper accepted a newline/second line"
[[ ! -e "$TMP/chpasswd.txt" ]] || fail "password helper called chpasswd on extra input"
printf 'bad\tpass\n' | env CHPASSWD_OUT="$TMP/chpasswd.txt" SUDO_USER=dmitriy \
    PATH="$BIN:/usr/bin:/bin" "$PASS_HELPER" dmitriy >/dev/null 2>&1 && \
    fail "password helper accepted a control character"
[[ ! -e "$TMP/chpasswd.txt" ]] || fail "password helper called chpasswd on a control character"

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
if grep -q 'END4PC_VERIFIED_BY_PASSWORD' "$DLG"; then
    fail "credentials dialog still passes secrets through the environment"
fi
grep -Fq 'newField.text + "\n\n1\n"' "$DLG" || \
    fail "PIN helper call does not send the password-verified stdin protocol"
grep -q 'helperPayload' "$DLG" || \
    fail "credentials dialog has no stdin payload property"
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

# Secrets go over stdin; sudo must not preserve the environment (-E) and the
# sudoers rules must be NOPASSWD only (no SETENV).
if grep -q '"sudo", "-n", "-E"' "$DLG"; then
    fail "credentials dialog still preserves the environment through sudo"
fi
grep -q 'stdinEnabled' "$DLG" || \
    fail "credentials dialog does not pass secrets over stdin"
grep -q 'helperProc.write' "$DLG" || \
    fail "credentials dialog does not write the helper stdin payload"
grep -q 'NOPASSWD: .*pin_helper' "$ROOT/install.sh" || \
    fail "installer does not allow NOPASSWD for the PIN helper"
grep -q 'NOPASSWD: .*pass_helper' "$ROOT/install.sh" || \
    fail "installer does not allow NOPASSWD for the password helper"
if grep -q 'SETENV: NOPASSWD:.*pin_helper\|SETENV: NOPASSWD:.*pass_helper' "$ROOT/install.sh"; then
    fail "installer still grants SETENV to the credential helpers"
fi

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

# --- Provisioning contracts (installer / sync / verify / dialog) -----------
# tpm2-tools must be installed on a fresh device: set-pin-helper and verify
# shell out to tpm2_createprimary/tpm2_create/tpm2_load/tpm2_unseal.
grep -Eq '^[[:space:]]*tpm2-tools([[:space:]#]|$)' "$ROOT/install-system.sh" || \
    fail "install-system.sh does not install tpm2-tools"

# Installer preflight must name every tool the helpers need.
for tool in tpm2_createprimary tpm2_create tpm2_load tpm2_unseal chpasswd sudo; do
    grep -q "$tool" "$ROOT/install.sh" || \
        fail "install.sh does not preflight/check for $tool"
done

# Sudoers must be visudo-validated with a backup before replacement.
grep -q 'visudo -cf' "$ROOT/install.sh" || \
    fail "install.sh does not validate the credential sudoers file with visudo -cf"
grep -q '\.bak' "$ROOT/install.sh" || \
    fail "install.sh does not back up the existing credential sudoers file"

# tss membership must not be gated on /dev/tpm* being present at install
# time (a device may enumerate later); the group may still not exist yet.
if grep -q '/dev/tpm' "$ROOT/install.sh"; then
    fail "install.sh still gates tss membership on /dev/tpm presence"
fi
grep -q 'usermod -aG tss "$TARGET_USER"' "$ROOT/install.sh" || \
    fail "install.sh does not add the target user to tss unconditionally on group presence"

# Legacy root-owned PIN seal must be migrated to the target user.
grep -q 'tpm2-pin' "$ROOT/install.sh" || \
    fail "install.sh does not migrate the legacy /etc/tpm2-pin seal ownership"
grep -q 'chown -R' "$ROOT/install.sh" || \
    fail "install.sh seal migration does not chown -R the PIN directory"

# verify() must check the credential provisioning, not just config files.
verify_body="$(sed -n '/^verify()/,/^}/p' "$ROOT/install.sh")"
[[ -n "$verify_body" ]] || fail "could not extract verify() from install.sh"
for needle in 'end4pc-set-pin' 'end4pc-set-password' 'NOPASSWD' 'tpm2_unseal' 'chpasswd' 'tss'; do
    grep -q "$needle" <<<"$verify_body" || \
        fail "verify() does not check credential provisioning for: $needle"
done

# Next-steps / skipped-helper remedy must be visible for the no-sudo path.
grep -q 'sudo ./install.sh' "$ROOT/install.sh" || \
    fail "install.sh does not name the remedy for skipped credential helpers"

# sync.sh must provision the credential helpers so QML updates cannot
# outrun the system helpers/sudoers they call.
grep -q 'end4pc-set-pin' "$ROOT/sync.sh" || \
    fail "sync.sh does not provision end4pc-set-pin"
grep -q 'end4pc-set-password' "$ROOT/sync.sh" || \
    fail "sync.sh does not provision end4pc-set-password"
grep -Eq 'NOPASSWD:.*end4pc-set-pin' "$ROOT/sync.sh" || \
    fail "sync.sh does not provision the NOPASSWD sudoers rule for the PIN helper"
grep -Eq 'SETENV: NOPASSWD:.*end4pc-set-pin' "$ROOT/sync.sh" && \
    fail "sync.sh still provisions a SETENV sudoers rule for the PIN helper"
grep -q 'visudo -cf' "$ROOT/sync.sh" || \
    fail "sync.sh does not validate the credential sudoers file with visudo -cf"
grep -q 'usermod -aG tss' "$ROOT/sync.sh" || \
    fail "sync.sh does not grant tss membership for TPM PIN unlock"

# setup-polkit-pin.sh must seed /etc/pam.d/polkit-1 from /usr/lib on systems
# (stock Arch) where only the latter exists.
grep -q '/usr/lib/pam.d/polkit-1' "$ROOT/scripts/tpm-pin/setup-polkit-pin.sh" || \
    fail "setup-polkit-pin.sh does not seed a missing /etc/pam.d/polkit-1"

# The installer must pass the target config root to setup-polkit-pin.sh so
# the pinForLowRisk flag lands in the target user's overrides, not root's.
grep -q 'END4PC_CONFIG_ROOT=' "$ROOT/install.sh" || \
    fail "install.sh does not pass END4PC_CONFIG_ROOT to setup-polkit-pin.sh"

# The dialog must capture helper stderr/stdout and surface it instead of
# only a generic failure message (established pattern: AvatarDropArea.qml).
grep -q 'StdioCollector' "$DLG" || \
    fail "credentials dialog does not collect helper output (StdioCollector)"
grep -q 'stderr:' "$DLG" || \
    fail "credentials dialog does not collect helper stderr"

# --- Legacy TPM PIN parent traversal ----------------------------------------
# verify.sh runs as the authenticating user (pam_exec) and must traverse
# /etc/tpm2-pin to reach the per-user seal. Legacy installs left the parent
# 0700 root-owned with a flat seal, so the helper must chmod the parent
# 0711 (execute-only: traverse without listing; per-user dir stays 0700 and
# seal files 0600 user-owned). A fresh-GUI run masks this via umask 0755.
grep -q 'chmod 711 "$PIN_ROOT"' "$ROOT/scripts/tpm-pin/set-pin-helper.sh" || \
    fail "set-pin-helper.sh does not chmod 711 the PIN parent directory"
[[ "$(stat -c '%a' "$TMP/pinroot")" == "711" ]] || \
    fail "PIN parent dir is not 0711 after a helper run (got $(stat -c '%a' "$TMP/pinroot"))"

# Installer and sync must migrate the legacy layout: parent 0711 plus the
# flat fallback seal (verify.sh falls back to /etc/tpm2-pin/seal.* when no
# per-user seal exists) chowned to the target user at 0600, without moving it.
grep -q 'chmod 711 /etc/tpm2-pin' "$ROOT/install.sh" || \
    fail "install.sh does not chmod 711 /etc/tpm2-pin for verifier traversal"
grep -q '/etc/tpm2-pin/seal.pub' "$ROOT/install.sh" || \
    fail "install.sh does not migrate the flat legacy PIN seal"
grep -q 'chmod 711 /etc/tpm2-pin' "$ROOT/sync.sh" || \
    fail "sync.sh does not chmod 711 /etc/tpm2-pin for verifier traversal"
grep -q '/etc/tpm2-pin/seal.pub' "$ROOT/sync.sh" || \
    fail "sync.sh does not migrate the flat legacy PIN seal"

echo "PASS: credential helpers contract"
