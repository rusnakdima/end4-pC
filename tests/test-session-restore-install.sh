#!/usr/bin/env bash
# Test install.sh's opt-out flag and the hypr-persist config deploy step.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

install_cli="$tmp/install.sh"
sed '/^main "\$@"$/d' "$root/install.sh" > "$install_cli"

export HOME="$tmp/home"
export XDG_CONFIG_HOME="$HOME/.config"
mkdir -p "$HOME/.config/hypr/hyprland"
execs="$HOME/.config/hypr/hyprland/execs.lua"
toml="$HOME/.config/hypr/hypr-persist.toml"
printf 'hl.exec_cmd("some-app")\n' > "$execs"

pass=0
fail=0
check() {
    local name="$1" condition="$2"
    if eval "$condition"; then
        printf 'PASS %s\n' "$name"
        pass=$((pass + 1))
    else
        printf 'FAIL %s\n' "$name"
        fail=$((fail + 1))
    fi
}

# Source the parser + functions only; main() was stripped above.
# shellcheck disable=SC1090
source "$install_cli" >/dev/null 2>&1 || true
if ! declare -F install_session_restore_config >/dev/null; then
    printf 'FAIL install.sh has no install_session_restore_config step\n'
    exit 1
fi
SCRIPT_DIR="$root"
SOURCE_DIR="$root"
TARGET_HOME="$HOME"
TARGET_USER="$(id -un)"
SESSION_RESTORE=1

install_session_restore_config >/dev/null 2>&1

check 'daemon autostart is added' \
    "grep -qF 'hl.exec_cmd(\"hypr-persist\")' '$execs'"
check 'existing autostart entry is preserved' \
    "grep -qF 'hl.exec_cmd(\"some-app\")' '$execs'"
check 'hypr-persist config is seeded' \
    "test -f '$toml' && grep -qF 'restore_on_start = true' '$toml'"

cp "$execs" "$tmp/execs.first"
cp "$toml" "$tmp/toml.first"
install_session_restore_config >/dev/null 2>&1
check 'second apply leaves execs.lua byte-identical' \
    "cmp -s '$tmp/execs.first' '$execs'"
check 'second apply leaves the config byte-identical' \
    "cmp -s '$tmp/toml.first' '$toml'"

printf '# my own settings\n' > "$toml"
install_session_restore_config >/dev/null 2>&1
check 'user edits to hypr-persist.toml survive reinstalls' \
    "test \"\$(cat '$toml')\" = '# my own settings'"

cp "$execs" "$tmp/execs.before-optout"
cp "$toml" "$tmp/toml.before-optout"
SESSION_RESTORE=0
install_session_restore_config >/dev/null 2>&1
check 'opt-out skips the deploy step' \
    "cmp -s '$tmp/execs.before-optout' '$execs' && cmp -s '$tmp/toml.before-optout' '$toml'"

# --version exits before validation, so source the parser in a subshell to
# exercise the fail-fast checks without touching any config.
( SESSION_RESTORE=2; source "$install_cli" >/dev/null 2>&1 ) && invalid_status=0 || invalid_status=$?
check 'invalid SESSION_RESTORE exits 2 before any write' "test $invalid_status -eq 2"
( source "$install_cli" --no-session-restore >/dev/null 2>&1 ) && flag_status=0 || flag_status=$?
check '--no-session-restore is accepted' "test $flag_status -eq 0"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
