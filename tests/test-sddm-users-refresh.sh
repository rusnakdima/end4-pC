#!/usr/bin/env bash
# The account watcher must never restart SDDM while a user session exists.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/sddm/refresh-sddm-users.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ -x "$SCRIPT" ]] || fail 'refresh-sddm-users.sh is missing or not executable'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin"

cat > "$tmp/bin/loginctl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_SESSIONS:-[]}"
EOF

cat > "$tmp/bin/logger" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

cat > "$tmp/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "is-active" ]]; then
    [[ "${FAKE_SDDM_ACTIVE:-1}" == "1" ]] && exit 0 || exit 3
fi
if [[ "$1" == "restart" && "$2" == "sddm" ]]; then
    touch "$FAKE_MARKER"
fi
exit 0
EOF
chmod 755 "$tmp/bin/loginctl" "$tmp/bin/logger" "$tmp/bin/systemctl"

marker="$tmp/restarted"
export FAKE_MARKER="$marker"
export PATH="$tmp/bin:$PATH"

# A normal user session is enough to defer the restart.
rm -f "$marker"
FAKE_SESSIONS='[{"session":"3","class":"user","seat":"seat0"},{"session":"c2","class":"greeter","seat":"seat0"}]' \
    "$SCRIPT"
[[ ! -e "$marker" ]] || fail 'restarted SDDM while a user session existed'

# A visible greeter with no user session may restart SDDM.
rm -f "$marker"
FAKE_SESSIONS='[{"session":"c2","class":"greeter","seat":"seat0"}]' \
    "$SCRIPT"
[[ -e "$marker" ]] || fail 'did not refresh the greeter when no session existed'

# Inactive SDDM is a no-op.
rm -f "$marker"
FAKE_SDDM_ACTIVE=0 FAKE_SESSIONS='[]' "$SCRIPT"
[[ ! -e "$marker" ]] || fail 'restarted inactive SDDM'

echo 'PASS: SDDM user watcher safety'
