#!/usr/bin/env bash
# Rewrite-on-install helpers must keep the target user's file readable.
# Under sudo, mktemp creates a root-owned 0600 file; mv would leave it that
# way, so matugen (and Hyprland) could no longer read their own config.
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

install_cli="$tmp/install.sh"
sed '/^main "\$@"$/d' "$root/install.sh" > "$install_cli"

export HOME="$tmp/home"
export XDG_CONFIG_HOME="$HOME/.config"
mkdir -p "$HOME/.config/matugen" "$HOME/.config/hypr/hyprland"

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

# shellcheck disable=SC1090
source "$install_cli" >/dev/null 2>&1 || true
TARGET_HOME="$HOME"
TARGET_USER="$(id -un)"
APP_THEMING_MATUGEN_HOOK=1
APP_THEMING_QT_ENV=1

cat > "$HOME/.config/matugen/config.toml" <<'TOML'
[config]
version_check = false

[templates.gtk3]
input_path = '~/.config/matugen/templates/gtk-3.0/gtk.css'
output_path = '~/.config/gtk-3.0/gtk.css'
TOML
chmod 644 "$HOME/.config/matugen/config.toml"

cat > "$HOME/.config/hypr/hyprland/env.lua" <<'LUA'
hl.env("QT_STYLE_OVERRIDE", "kvantum")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
LUA
chmod 644 "$HOME/.config/hypr/hyprland/env.lua"

install_matugen_app_hooks >/dev/null 2>&1
apply_qt_style_env >/dev/null 2>&1

check 'matugen hooks were installed' \
    "grep -qF 'post_hook' '$HOME/.config/matugen/config.toml'"
check 'matugen config keeps its original mode' \
    "test \"\$(stat -c %a '$HOME/.config/matugen/config.toml')\" = 644"
check 'matugen config keeps its owner' \
    "test \"\$(stat -c %U '$HOME/.config/matugen/config.toml')\" = '$TARGET_USER'"
check 'hyprland env keeps its original mode' \
    "test \"\$(stat -c %a '$HOME/.config/hypr/hyprland/env.lua')\" = 644"
check 'stale Qt style override removed from env.lua' \
    "! grep -qF 'QT_STYLE_OVERRIDE' '$HOME/.config/hypr/hyprland/env.lua'"
check 'unrelated env entry preserved' \
    "grep -qF 'QT_QPA_PLATFORMTHEME' '$HOME/.config/hypr/hyprland/env.lua'"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" -eq 0 ]]
