#!/usr/bin/env bash
# Regression tests for the findings from the TPM PIN whole-branch review.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

PS="$ROOT/services/PolkitService.qml"
LC="$ROOT/modules/common/panels/lock/LockContext.qml"
WL="$ROOT/modules/waffle/lock/WaffleLock.qml"
LS="$ROOT/modules/ii/lock/LockSurface.qml"
SETUP="$ROOT/scripts/tpm-pin/setup-polkit-pin.sh"

# 1. Multi-turn polkit conversation: interaction is driven by each prompt.
grep -q 'onIsResponseRequiredChanged' "$PS" || fail "polkit interaction ignores new response-required prompts"
grep -q 'onInputPromptChanged' "$PS" || fail "polkit interaction ignores new input prompts"

# 2. Provisioning turns the UI feature on and off with the system change.
for f in "$ROOT/modules/ii/polkit/PolkitContent.qml" "$ROOT/modules/waffle/polkit/WPolkitContent.qml"; do
    grep -q 'supplementaryMessage' "$f" || fail "$f does not show PAM supplementary messages"
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/config/illogical-impulse" "$TMP/pam.d" "$TMP/autostart"
printf '{}' >"$TMP/config/illogical-impulse/user-overrides.json"
printf 'auth required pam_unix.so\n' >"$TMP/pam.d/polkit-1"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/verify"
chmod +x "$TMP/verify"
export END4PC_TPM_VERIFY_DEST="$TMP/verify"
"$SETUP" --install --pam-dir "$TMP/pam.d" --autostart-dir "$TMP/autostart" \
    --config-root "$TMP/config" >/dev/null 2>&1 || fail "--install failed"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "--install did not enable polkit.pinForLowRisk"
import json, sys
assert json.load(open(sys.argv[1]))["polkit"]["pinForLowRisk"] is True
PY
"$SETUP" --uninstall --pam-dir "$TMP/pam.d" --autostart-dir "$TMP/autostart" \
    --config-root "$TMP/config" >/dev/null 2>&1 || fail "--uninstall failed"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "--uninstall did not restore polkit.pinForLowRisk"
import json, sys
assert json.load(open(sys.argv[1])).get("polkit", {}).get("pinForLowRisk", False) is False
PY

# 3. On-screen submit buttons honour PIN mode.
grep -q 'onClicked: root.submit()' "$WL" || fail "Waffle submit button is not wired to the shared submit path"
grep -A4 'onReleased: {' "$LS" | grep -q 'root.submit()' || fail "II submit button is not wired to the shared submit path"

# 4. PIN failure clears the failure flag and the surfaces track the context.
grep -q 'onPinTextChanged' "$LC" || fail "pinText changes do not clear the failure state"
for f in "$WL" "$LS"; do
    grep -q 'pinMode: context.authMethod === LockContext.AuthMethodEnum.Pin' "$f" || \
        fail "$f does not derive pinMode from the shared context"
done

# 5. Material-shape password dots reflect the PIN length too.
grep -q 'root.pinMode ? root.context.pinText.length : root.context.currentText.length' "$LS" || \
    fail "password shape chars ignore PIN input"

echo "PASS: TPM PIN review fixes"
