#!/usr/bin/env bash
# Start the end4-pC Quickshell with a complete compositor environment.
#
# Why this exists: a Quickshell launched without
# HYPRLAND_INSTANCE_SIGNATURE cannot talk to Hyprland's socket. The shell
# looks alive, but workspace tracking, the launcher's workspace content
# and the Alt+Tab window switcher silently break (2026-12-11 incident:
# both monitors showed workspace 1). Hyprland passes the signature to
# children it spawns at login, but manual relaunches from a terminal
# lose it. This launcher rediscovers the live signature from its socket
# on every start, so autostart and manual starts are equally healthy.
#
# Usage:
#   quickshell-launch.sh            start if not running (healthy)
#   quickshell-launch.sh --restart  replace the running instance
set -uo pipefail

config_path="${QS_CONFIG_PATH:-$HOME/.config/quickshell/end4-pC}"
restart=0
case "${1:-}" in
    --restart) restart=1 ;;
    "") ;;
    *) echo "quickshell-launch: unknown option: $1" >&2; exit 2 ;;
esac

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export XDG_RUNTIME_DIR="$runtime_dir"

find_live_signature() {
    local best="" d pid
    for d in "$runtime_dir"/hypr/*; do
        [[ -S "$d/.socket.sock" ]] || continue
        pid=""
        [[ -f "$d/hyprland.lock" ]] && pid="$(head -n 1 "$d/hyprland.lock" 2>/dev/null || true)"
        if [[ "$pid" =~ ^[0-9]+$ && -d "/proc/$pid" ]]; then
            echo "${d##*/}"
            return 0
        fi
        if [[ -z "$best" || "$d/.socket.sock" -nt "$best/.socket.sock" ]]; then
            best="$d"
        fi
    done
    [[ -n "$best" ]] && echo "${best##*/}"
    return 0
}

signature=""
for _ in $(seq 1 40); do
    signature="$(find_live_signature)"
    [[ -n "$signature" ]] && break
    sleep 0.5
done
if [[ -z "$signature" ]]; then
    echo "quickshell-launch: no live Hyprland socket under $runtime_dir/hypr" >&2
    exit 1
fi
export HYPRLAND_INSTANCE_SIGNATURE="$signature"

# The compositor creates its Wayland socket during startup. Launching before
# it exists made Qt abort with "no Qt platform plugin could be initialized"
# (observed 2026-12-22: first login after boot dropped straight back to SDDM).
wait_for_wayland_display() {
    local d sock
    for _ in $(seq 1 40); do
        d="${WAYLAND_DISPLAY:-}"
        if [[ -n "$d" && -S "$runtime_dir/$d" ]]; then
            printf '%s\n' "$d"
            return 0
        fi
        for sock in "$runtime_dir"/wayland-*; do
            if [[ -S "$sock" ]]; then
                printf '%s\n' "${sock##*/}"
                return 0
            fi
        done
        sleep 0.5
    done
    return 1
}

if ! display="$(wait_for_wayland_display)"; then
    echo "quickshell-launch: no Wayland socket under $runtime_dir" >&2
    exit 1
fi
export WAYLAND_DISPLAY="$display"
# Do not hand Qt a stale X display as its xcb fallback: a dead :1 makes the
# platform-plugin init abort instead of failing back cleanly.
if [[ -n "${DISPLAY:-}" ]]; then
    xnum="${DISPLAY#:}"
    xnum="${xnum%%.*}"
    [[ -S "/tmp/.X11-unix/X$xnum" ]] || unset DISPLAY
fi

shell_pattern='(^|/)qs .*(-c end4-pC|-p [^[:space:]]*/end4-pC)( |$)'
shell_pids() {
    pgrep -f "$shell_pattern" 2>/dev/null || true
}

instance_env_signature() {
    local pid="$1"
    tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null \
        | sed -n 's/^HYPRLAND_INSTANCE_SIGNATURE=//p' | head -1
}

existing="$(shell_pids | head -1)"
if [[ -n "$existing" && "$restart" -eq 0 ]]; then
    if [[ "$(instance_env_signature "$existing")" == "$signature" ]]; then
        echo "quickshell-launch: shell already running healthy (pid $existing)"
        exit 0
    fi
    echo "quickshell-launch: running shell (pid $existing) has a stale" >&2
    echo "HYPRLAND_INSTANCE_SIGNATURE; run scripts/health-check.sh --fix" >&2
    echo "or quickshell-launch.sh --restart to replace it." >&2
    exit 1
fi

if [[ -n "$existing" && "$restart" -eq 1 ]]; then
    echo "quickshell-launch: restarting shell (pid $existing)"
    kill -TERM "$existing" 2>/dev/null || true
    for _ in $(seq 1 20); do
        kill -0 "$existing" 2>/dev/null || break
        sleep 0.5
    done
    kill -9 "$existing" 2>/dev/null || true
    sleep 1
fi

# Qt aborts (it does not fail cleanly) when the platform plugin cannot
# initialize, so retry a couple of times before giving up: a transient
# compositor or GPU hiccup at login must not end the whole session.
attempt=0
while :; do
    qs -n -p "$config_path"
    status=$?
    (( status == 0 )) && exit 0
    attempt=$((attempt + 1))
    if (( attempt >= 3 )); then
        echo "quickshell-launch: shell exited with status $status" >&2
        exit "$status"
    fi
    echo "quickshell-launch: shell exited with status $status; retrying ($attempt/3)" >&2
    sleep 1
done
