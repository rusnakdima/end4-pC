#!/usr/bin/env bash
# Print the signature of the Hyprland instance that owns a live command socket.
#
# A compositor that crashes during startup leaves its runtime directory behind,
# and its log can keep that directory newer than the instance that is really
# running. Anything that starts the shell must use this resolver instead of the
# newest directory or an inherited HYPRLAND_INSTANCE_SIGNATURE: without
# .socket.sock, hyprctl and global shortcuts cannot reach the compositor.
set -uo pipefail

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
hypr_root="$runtime_dir/hypr"
current="${HYPRLAND_INSTANCE_SIGNATURE:-}"

if [[ -n "$current" && -S "$hypr_root/$current/.socket.sock" ]]; then
    printf '%s\n' "$current"
    exit 0
fi

best=""
for dir in "$hypr_root"/*; do
    [[ -S "$dir/.socket.sock" ]] || continue
    pid=""
    [[ -f "$dir/hyprland.lock" ]] && pid="$(cat "$dir/hyprland.lock" 2>/dev/null || true)"
    if [[ "$pid" =~ ^[0-9]+$ && -d "/proc/$pid" ]]; then
        printf '%s\n' "${dir##*/}"
        exit 0
    fi
    if [[ -z "$best" || "$dir/.socket.sock" -nt "$best/.socket.sock" ]]; then
        best="$dir"
    fi
done

if [[ -n "$best" ]]; then
    printf '%s\n' "${best##*/}"
    exit 0
fi

# No live socket (compositor not up yet): keep the inherited value.
printf '%s\n' "$current"
