#!/usr/bin/env bash
# Contract test for the opt-in polkit PIN provisioning helper. Temp dirs only;
# no system PAM or autostart file is touched.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/fido2/setup-polkit-pin.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }

[[ -x "$SCRIPT" ]] || fail "setup-polkit-pin.sh is missing or not executable"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PAM="$TMP/pam.d"
AUTO="$TMP/autostart"
mkdir -p "$PAM" "$AUTO" "$TMP/config/illogical-impulse"
printf 'auth required pam_env.so\nauth required pam_unix.so\n' >"$PAM/polkit-1"
printf '{}' >"$TMP/config/illogical-impulse/user-overrides.json"
CFG=(--config-root "$TMP/config")
printf '[Desktop Entry]\nName=Old agent\nExec=old-agent\n' >"$AUTO/polkit-kde-authentication-agent-1.desktop"

# --check on an unprovisioned tree fails without changing anything.
"$SCRIPT" --check --pam-dir "$PAM" --autostart-dir "$AUTO" "${CFG[@]}" >/dev/null 2>&1 && \
    fail "--check passed on an unprovisioned tree"
grep -q 'pam_u2f' "$PAM/polkit-1" && fail "--check modified the PAM stack"

# --install adds pam_u2f, keeps a backup, and disables the old agent.
"$SCRIPT" --install --pam-dir "$PAM" --autostart-dir "$AUTO" "${CFG[@]}" >/dev/null 2>&1 || \
    fail "--install failed"
grep -q 'pam_u2f.so.*pinverification=1' "$PAM/polkit-1" || fail "pam_u2f rule missing"
[[ -f "$PAM/polkit-1.bak" ]] || fail "no PAM backup was kept"
[[ -f "$AUTO/polkit-kde-authentication-agent-1.desktop.disabled" ]] || \
    fail "old polkit agent was not disabled"
"$SCRIPT" --check --pam-dir "$PAM" --autostart-dir "$AUTO" "${CFG[@]}" >/dev/null 2>&1 || \
    fail "--check failed after provisioning"

# --uninstall restores both files.
"$SCRIPT" --uninstall --pam-dir "$PAM" --autostart-dir "$AUTO" "${CFG[@]}" >/dev/null 2>&1 || \
    fail "--uninstall failed"
! grep -q 'pam_u2f' "$PAM/polkit-1" || fail "pam_u2f rule survived uninstall"
[[ -f "$AUTO/polkit-kde-authentication-agent-1.desktop" ]] || fail "old agent was not restored"

echo "PASS: polkit PIN provisioning contract"
