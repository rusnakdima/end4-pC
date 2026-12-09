#!/usr/bin/env bash
# Contract test for the opt-in polkit TPM PIN provisioning helper. Temp dirs
# only; no system PAM or autostart file is touched.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/tpm-pin/setup-polkit-pin.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "$SCRIPT" ]] || fail "setup-polkit-pin.sh is missing or not executable"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PAM="$TMP/pam.d"
AUTO="$TMP/autostart"
mkdir -p "$PAM" "$AUTO" "$TMP/config/illogical-impulse"
printf 'auth required pam_env.so\nauth required pam_unix.so\n' >"$PAM/polkit-1"
printf '{}' >"$TMP/config/illogical-impulse/user-overrides.json"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/verify"
chmod +x "$TMP/verify"
CFG=(--config-root "$TMP/config")
ARGS=(--pam-dir "$PAM" --autostart-dir "$AUTO" "${CFG[@]}")
printf '[Desktop Entry]\nName=Old agent\nExec=old-agent\n' >"$AUTO/polkit-kde-authentication-agent-1.desktop"

# --check on an unprovisioned tree fails without changing anything.
env END4PC_TPM_VERIFY_DEST="$TMP/verify" "$SCRIPT" --check "${ARGS[@]}" >/dev/null 2>&1 && \
    fail "--check passed on an unprovisioned tree"
! grep -q 'pam_exec.so' "$PAM/polkit-1" || fail "--check modified the PAM stack"

# --install adds the rule, keeps a backup, disables the old agent, enables the UI.
env END4PC_TPM_VERIFY_DEST="$TMP/verify" "$SCRIPT" --install "${ARGS[@]}" >/dev/null 2>&1 || \
    fail "--install failed"
grep -q 'pam_exec.so expose_authtok' "$PAM/polkit-1" || fail "pam_exec rule missing"
[[ -f "$PAM/polkit-1.bak" ]] || fail "no PAM backup was kept"
[[ -f "$AUTO/polkit-kde-authentication-agent-1.desktop.disabled" ]] || \
    fail "old polkit agent was not disabled"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "config flag not enabled"
import json, sys
assert json.load(open(sys.argv[1]))["polkit"]["pinForLowRisk"] is True
PY
env END4PC_TPM_VERIFY_DEST="$TMP/verify" "$SCRIPT" --check "${ARGS[@]}" >/dev/null 2>&1 || \
    fail "--check failed after provisioning"

# --uninstall restores everything.
env END4PC_TPM_VERIFY_DEST="$TMP/verify" "$SCRIPT" --uninstall "${ARGS[@]}" >/dev/null 2>&1 || \
    fail "--uninstall failed"
! grep -q 'pam_exec.so' "$PAM/polkit-1" || fail "pam_exec rule survived uninstall"
[[ -f "$AUTO/polkit-kde-authentication-agent-1.desktop" ]] || fail "old agent was not restored"
python3 - "$TMP/config/illogical-impulse/user-overrides.json" <<'PY' || fail "config flag not restored"
import json, sys
assert json.load(open(sys.argv[1])).get("polkit", {}).get("pinForLowRisk", False) is False
PY

echo "PASS: polkit TPM PIN provisioning contract"
