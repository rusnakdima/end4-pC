#!/usr/bin/env bash
# Test install.sh's managed "undecorated normal windows" patch.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

install_cli="$tmp/install.sh"
sed '/^main "\$@"$/d' "$root/install.sh" > "$install_cli"

export HOME="$tmp/home"
export XDG_CONFIG_HOME="$HOME/.config"
mkdir -p "$HOME/.config/hypr/hyprland"
conf="$HOME/.config/hypr/hyprland/general.lua"
printf 'hl.config({ general = { gaps_in = 4 } })\n' > "$conf"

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
TARGET_HOME="$HOME"
TARGET_USER="$(id -un)"
UNDECORATED_WINDOWS=1

patch_hyprland_undecorated_windows >/dev/null 2>&1

check 'guard block is written' \
    "grep -qF -- '-- >>> end4-pC undecorated windows (managed)' '$conf' && grep -qF -- '-- <<< end4-pC undecorated windows' '$conf'"
check 'border size is zero' \
    "grep -qF 'border_size = 0' '$conf'"
check 'rounding is zero' \
    "grep -qF 'rounding = 0' '$conf'"
check 'shadow is disabled' \
    "grep -qF 'shadow = { enabled = false }' '$conf'"
check 'original config is preserved' \
    "grep -qF 'gaps_in = 4' '$conf'"
check 'backup was made before first edit' \
    "test -f '$conf.app-theming-backup'"

cp "$conf" "$tmp/first.lua"
patch_hyprland_undecorated_windows >/dev/null 2>&1
check 'second apply is byte-identical' \
    "cmp -s '$tmp/first.lua' '$conf'"

UNDECORATED_WINDOWS=0
patch_hyprland_undecorated_windows >/dev/null 2>&1
check 'opt-out leaves the file untouched' \
    "cmp -s '$tmp/first.lua' '$conf'"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
