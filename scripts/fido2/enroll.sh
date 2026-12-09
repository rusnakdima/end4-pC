#!/usr/bin/env bash
# Enroll a FIDO2 security key as a separate PIN sign-in method for end4-pC.
#
# The key's own PIN is never read or stored here: pamu2fcfg registers a
# credential marked +pin, and pam_u2f asks for the PIN at authentication time.
set -euo pipefail

AUTHFILE="/etc/fido2/u2f_keys"
CONFIG_ROOT="${END4PC_CONFIG_ROOT:-${XDG_CONFIG_HOME:-$HOME/.config}}"
CHECK_ONLY=0

usage() {
    cat <<'EOF'
Usage: enroll.sh [--check] [--authfile PATH] [--config-root PATH]

  --check          Verify an existing enrollment without changing anything.
  --authfile PATH  Override the credential mapping file (default /etc/fido2/u2f_keys).
  --config-root PATH  Override the config root (default $XDG_CONFIG_HOME or ~/.config).
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check) CHECK_ONLY=1; shift ;;
        --authfile) [[ $# -ge 2 ]] || { echo "error: --authfile needs a path" >&2; exit 2; }; AUTHFILE="$2"; shift 2 ;;
        --config-root) [[ $# -ge 2 ]] || { echo "error: --config-root needs a path" >&2; exit 2; }; CONFIG_ROOT="$2"; shift 2 ;;
        --help|-h) usage; exit 0 ;;
        *) echo "error: unknown option $1" >&2; usage >&2; exit 2 ;;
    esac
done

fail() { echo "enroll: $*" >&2; exit 1; }

check_enrollment() {
    [[ -f "$AUTHFILE" ]] || return 1
    [[ "$(stat -c '%a' "$AUTHFILE" 2>/dev/null || echo 000)" == "600" ]] || return 1
    grep -q ',+pin' "$AUTHFILE" || return 1
}

if [[ "$CHECK_ONLY" -eq 1 ]]; then
    check_enrollment || fail "no FIDO2 PIN enrollment found at $AUTHFILE"
    echo "enroll: FIDO2 PIN enrollment present at $AUTHFILE"
    exit 0
fi

command -v pamu2fcfg >/dev/null 2>&1 || fail "pamu2fcfg not found (install the pam-u2f package)"
command -v fido2-token >/dev/null 2>&1 || fail "fido2-token not found (install libfido2 tools)"

# Refuse to enroll when no authenticator is present.
devices="$(fido2-token -L 2>/dev/null || true)"
[[ -n "$devices" ]] || fail "no FIDO2 device detected by fido2-token -L"

# Require the key to have a PIN set. pamu2fcfg --pin-verification registers a
# credential that pam_u2f will only accept after PIN verification.
echo "enroll: touch your security key and enter its PIN when prompted"
mapping="$(pamu2fcfg --pin-verification)" || fail "pamu2fcfg failed"
[[ "$mapping" == *",+pin" ]] || fail "pamu2fcfg did not produce a +pin credential"

authdir="$(dirname "$AUTHFILE")"
mkdir -p "$authdir"
umask 077
tmpfile="$(mktemp "$authdir/.u2f_keys.XXXXXX")"
trap 'rm -f "$tmpfile"' EXIT
printf '%s\n' "$mapping" >"$tmpfile"
if [[ "$AUTHFILE" == /etc/* ]]; then
    chown root:root "$tmpfile"
fi
chmod 600 "$tmpfile"
mv -f "$tmpfile" "$AUTHFILE"
trap - EXIT

# Turn the method on in the user's config layer, leaving system defaults alone.
overrides="$CONFIG_ROOT/illogical-impulse/user-overrides.json"
if [[ -f "$overrides" ]]; then
    python3 - "$overrides" <<'PY' || fail "could not update $overrides"
import json, sys
path = sys.argv[1]
with open(path) as f:
    data = json.load(f)
data.setdefault("lock", {}).setdefault("security", {}).setdefault("pin", {})["enabled"] = True
with open(path, "w") as f:
    json.dump(data, f)
PY
else
    echo "enroll: user-overrides.json not found at $overrides; enable the PIN switch in Settings"
fi

echo "enroll: FIDO2 PIN sign-in enrolled in $AUTHFILE"
