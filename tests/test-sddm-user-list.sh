#!/usr/bin/env bash
# Contract test: the lock-screen wrapper and the shared helper agree with
# SDDM's real config precedence and ignore editor backups.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
WRAPPER="$ROOT/scripts/switchuser/list-users.sh"
HELPER="$ROOT/scripts/sddm/sddm-users.py"

[[ -x "$WRAPPER" ]] || fail 'list-users.sh is missing or not executable'
[[ -f "$HELPER" ]] || fail 'sddm-users.py is missing'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/system" "$tmp/conf"
printf '[Users]\nMinimumUid=1000\nMaximumUid=60513\n' > "$tmp/system/default.conf"
printf '[Users]\nMaximumUid=60513\n' > "$tmp/conf/theme.conf"
printf '[Users]\nMaximumUid=4294967294\n' > "$tmp/conf/theme.conf.bak-1"
cat > "$tmp/passwd" <<'EOF'
root:x:0:0:root:/root:/bin/bash
dmitriy:x:1000:1000::/home/dmitriy:/usr/bin/fish
sddm:x:955:955::/var/lib/sddm:/usr/bin/nologin
d.rusnak:x:1354406175:1354406175::/home/d.rusnak:/bin/bash
edgeuser:x:60513:60513::/home/edgeuser:/bin/bash
EOF

out="$(END4PC_SDDM_SYSTEM_DIR="$tmp/system" END4PC_SDDM_DIR="$tmp/conf" \
    END4PC_SDDM_CONF="$tmp/main.conf" END4PC_PASSWD_FILE="$tmp/passwd" \
    "$WRAPPER")"
[[ "$out" == $'dmitriy\nedgeuser' ]] || fail "unexpected list: $out"

END4PC_SDDM_SYSTEM_DIR="$tmp/system" END4PC_SDDM_DIR="$tmp/conf" \
    END4PC_SDDM_CONF="$tmp/main.conf" \
    python3 "$HELPER" normalize >/dev/null
[[ -e "$tmp/conf/disabled/theme.conf.bak-1" ]] || fail 'backup was not quarantined'
[[ ! -e "$tmp/conf/theme.conf.bak-1" ]] || fail 'backup still active'

echo 'PASS: SDDM user list precedence and quarantine'
