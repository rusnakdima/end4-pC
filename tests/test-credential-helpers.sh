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
END4PC_CURRENT_PIN=1234 END4PC_NEW_PIN=5678 env "${ENV[@]}" "$PIN_HELPER" dmitriy >"$TMP/out" 2>&1 || \
    fail "PIN change failed with the correct current PIN: $(cat "$TMP/out")"
[[ -x "$TMP/verify" ]] || fail "verifier was not installed"
[[ "$(stat -c '%a' "$TMP/pinroot/dmitriy/seal.pub")" == "600" ]] || fail "new seal is not 0600"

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

# WindowDialog fills its parent, so the Loader must fill the settings page.
python3 - "$ROOT/modules/ii/settings/pages/PrivacySecurityConfig.qml" <<'PY' || fail "credentials dialog Loader is not anchored to the page"
import sys
line = open(sys.argv[1]).read().split("Loader {")[-1]
assert "anchors.fill: parent" in line.split("}")[0]
PY

echo "PASS: credential helpers contract"
