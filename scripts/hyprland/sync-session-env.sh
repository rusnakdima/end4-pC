#!/usr/bin/env bash
# Refresh the systemd --user environment from the live Hyprland session.
#
# Hyprland's children receive the live WAYLAND_DISPLAY, DISPLAY and
# HYPRLAND_INSTANCE_SIGNATURE, but the systemd user manager only keeps what
# was imported at login. When a later session picks a different Xwayland
# display, a shell started through systemd inherits the stale value and X11
# applications launched from the theme fail with "Unable to open X11 display".
#
# Resolve the values from the live sockets (gui-env.sh) and the live
# compositor (live-hypr-instance.sh) instead of trusting the caller, then
# publish them to D-Bus activation and to systemd.
#
# Usage:
#   sync-session-env.sh          Refresh D-Bus and the systemd user manager.
#   sync-session-env.sh --print  Print the resolved NAME=VALUE pairs only.
set -uo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
print_only=0

case "${1:-}" in
    --print) print_only=1 ;;
    -h|--help)
        sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
    "") ;;
    *) printf '%s: unknown option: %s\n' "${0##*/}" "$1" >&2; exit 2 ;;
esac

# shellcheck source=../gui-env.sh
. "$script_dir/../gui-env.sh"

signature=$(bash "$script_dir/live-hypr-instance.sh" 2>/dev/null || true)

env_args=()
add_var() {
    local name=$1 value=${2:-}
    [[ -n "$value" ]] && env_args+=("$name=$value")
}

# This helper is Hyprland-specific. Do not trust a caller that still carries
# "KDE" or "unspecified" from the greeter or a previous desktop.
add_var XDG_CURRENT_DESKTOP Hyprland
add_var XDG_SESSION_TYPE wayland
add_var HYPRLAND_INSTANCE_SIGNATURE "$signature"
add_var WAYLAND_DISPLAY "${WAYLAND_DISPLAY:-}"
add_var DISPLAY "${DISPLAY:-}"
add_var XAUTHORITY "${XAUTHORITY:-}"

if [[ $print_only -eq 1 ]]; then
    printf '%s\n' "${env_args[@]}"
    exit 0
fi

updated=0
if command -v dbus-update-activation-environment >/dev/null 2>&1; then
    if dbus-update-activation-environment --systemd "${env_args[@]}"; then
        updated=1
    else
        echo "sync-session-env: dbus-update-activation-environment failed" >&2
    fi
fi

if command -v systemctl >/dev/null 2>&1; then
    if systemctl --user set-environment "${env_args[@]}"; then
        updated=1
    else
        echo "sync-session-env: systemctl --user set-environment failed" >&2
    fi
fi

if [[ $updated -eq 0 ]]; then
    echo "sync-session-env: no session environment was updated" >&2
    exit 1
fi
