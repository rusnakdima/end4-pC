#!/usr/bin/env bash
# Reload the running quickshell theme through its own IPC bridge.
#
# Quickshell hot-reloads on QML file changes, but a deploy must not rely on
# that: the reload has to be explicit and it must never kill the shell (the
# lock surface lives in it -- see docs/superpowers/specs/2026-11-26-pip-lmb-and-
# reload-design.md). The only exception is starting a shell when none is
# running at all.
set -uo pipefail

PROG=${0##*/}
usage() {
    cat <<'EOF'
Usage: reload-shell.sh [OPTIONS]

Ask the running end4-pC quickshell instance to reload its theme. Unsafe when
the session is locked, so the lock state is checked first. No processes are
killed; a new shell is only started when no instance is running.

Options:
  -h, --help   Show this help and exit.

Environment:
  END4PC_TARGET_USER   User owning the session (default: SUDO_USER or caller).
  END4PC_TARGET_HOME   That user's home (default: looked up via getent).
  WAYLAND_DISPLAY      Override display detection.
  XDG_RUNTIME_DIR      Override runtime dir detection.
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    "") ;;
    *) echo "$PROG: unknown option: $1 (try --help)" >&2; exit 2 ;;
esac

target_user="${END4PC_TARGET_USER:-${SUDO_USER:-$(id -un)}}"
target_home="${END4PC_TARGET_HOME:-}"
[[ -n "$target_home" ]] || target_home="$(getent passwd "$target_user" | cut -d: -f6)"
runtime_dir="${XDG_RUNTIME_DIR:-}"
if [[ -z "$runtime_dir" || ! -d "$runtime_dir" ]]; then
    runtime_dir="/run/user/$(id -u "$target_user" 2>/dev/null || echo 0)"
fi

# Discover the display from the target user's runtime dir instead of assuming
# wayland-1: installers are frequently run from a TTY or over ssh.
display="${WAYLAND_DISPLAY:-}"
# A caller (TTY, sudo, old session) can export a display whose socket no longer
# exists. Only trust it when it is actually bound in this runtime dir.
if [[ -z "$display" || ! -S "$runtime_dir/$display" ]]; then
    display=""
    best=""
    for sock in "$runtime_dir"/wayland-*; do
        [[ -S "$sock" ]] || continue
        if [[ -z "$best" || "$sock" -nt "$best" ]]; then best="$sock"; fi
    done
    [[ -n "$best" ]] && display="$(basename "$best")"
fi

# Xwayland: a reload launched from a stale terminal (DISPLAY=:1 when Xwayland
# is :0) must not hand that value to the new shell. Resolve the live X socket
# owned by the target user; leave a host-qualified remote DISPLAY alone.
x_display="${DISPLAY:-}"
if [[ -z "$x_display" || "$x_display" =~ ^:[0-9]+$ ]]; then
    live_x=""
    best_x=""
    for sock in /tmp/.X11-unix/X[0-9]*; do
        [[ -S "$sock" ]] || continue
        [[ "$(stat -c %U "$sock" 2>/dev/null || true)" == "$target_user" ]] || continue
        if [[ -z "$best_x" || "$sock" -nt "$best_x" ]]; then best_x="$sock"; fi
    done
    # Ask Xwayland for its own DISPLAY. Scanning every socket with fuser is
    # slow and a stale Xvfb is also live and user-owned, so neither the
    # "newest socket" nor the "user-owned socket" check is reliable.
    for pid in $(pgrep -x Xwayland 2>/dev/null); do
        [[ "$(stat -c %U "/proc/$pid" 2>/dev/null || true)" == "$target_user" ]] || continue
        [[ -r "/proc/$pid/environ" ]] || continue
        dispenv=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | grep '^DISPLAY=' | head -1)
        num="${dispenv#DISPLAY=}"
        [[ "$num" =~ ^:[0-9]+$ ]] || continue
        [[ -S "/tmp/.X11-unix/X${num#:}" ]] || continue
        live_x="$num"
        break
    done
    if [[ -n "$live_x" ]]; then
        [[ "$x_display" == "$live_x" ]] || x_display="$live_x"
    elif [[ -z "$x_display" || ! -S "/tmp/.X11-unix/X${x_display#:}" ]]; then
        x_display=""
        [[ -n "$best_x" ]] && x_display=":${best_x##*/X}"
    fi
fi

# The IPC call needs the compositor signature as well as the display. An
# inherited signature may point at a Hyprland that crashed during startup; its
# directory is often newer than the live one, but it has no command socket.
# Never use a signature without a live .socket.sock.
signature="${HYPRLAND_INSTANCE_SIGNATURE:-}"
if [[ -z "$signature" || ! -S "$runtime_dir/hypr/$signature/.socket.sock" ]]; then
    signature=""
    best=""
    for d in "$runtime_dir"/hypr/*; do
        [[ -S "$d/.socket.sock" ]] || continue
        # hyprland.lock records the PID of the owning compositor.
        local_pid=""
        [[ -f "$d/hyprland.lock" ]] && local_pid="$(cat "$d/hyprland.lock" 2>/dev/null || true)"
        if [[ "$local_pid" =~ ^[0-9]+$ && -d "/proc/$local_pid" ]]; then
            signature="${d##*/}"
            break
        fi
        if [[ -z "$best" || "$d/.socket.sock" -nt "$best/.socket.sock" ]]; then
            best="$d"
        fi
    done
    if [[ -z "$signature" && -n "$best" ]]; then
        signature="${best##*/}"
    fi
fi

as_target() {
    if [[ $(id -u) -eq 0 && "$target_user" != root ]] && command -v runuser >/dev/null 2>&1; then
        runuser -u "$target_user" -- env "$@"
    else
        env "$@"
    fi
}

if ! command -v qs >/dev/null 2>&1; then
    echo "$PROG: qs not found; QML will be picked up on next shell start"
    exit 0
fi
if [[ -z "$display" ]]; then
    echo "$PROG: no Wayland socket for $target_user; skipping live reload" >&2
    exit 0
fi

env_args=("WAYLAND_DISPLAY=$display" "XDG_RUNTIME_DIR=$runtime_dir"
    "QT_FFMPEG_DECODING_HW_DEVICE_TYPES=,")
[[ -n "$x_display" ]] && env_args+=("DISPLAY=$x_display")
if [[ -r "$target_home/.Xauthority" ]]; then
    env_args+=("XAUTHORITY=$target_home/.Xauthority")
fi
[[ -n "$signature" ]] && env_args+=("HYPRLAND_INSTANCE_SIGNATURE=$signature")

shell_config="$target_home/.config/quickshell/end4-pC"
id_helper="${END4PC_SHELL_ID_HELPER:-$shell_config/scripts/hyprland/live-shell-id.sh}"

# The live shell is path-launched (`qs -n -p <config>`), so `qs -c end4-pC`
# cannot see it. Find it by process, then address it by the instance id from
# `qs list --all`. Never start a second shell while one is already running.
shell_pattern='(^|/)qs .*(-c end4-pC|-p [^[:space:]]*/end4-pC)$'
shell_pids="$(as_target "${env_args[@]}" pgrep -f "$shell_pattern" 2>/dev/null || true)"

if [[ -n "$shell_pids" ]]; then
    shell_id="$(as_target "${env_args[@]}" bash "$id_helper" "$shell_config/shell.qml" 2>/dev/null || true)"
    if [[ -z "$shell_id" ]]; then
        echo "$PROG: shell is running but its IPC instance was not found; refusing to start a duplicate" >&2
        exit 1
    fi

    # A reload while the lock surface is up destroys it (incident 2026-11-12).
    state="$(as_target "${env_args[@]}" qs ipc --id "$shell_id" call lock status 2>/dev/null)" || state=""
    if [[ "$state" == locked* ]]; then
        echo "$PROG: session is locked -- skipping shell reload"
        exit 0
    fi

    # The engine tears down its IPC socket inside Quickshell.reload(true), so
    # the reply never arrives. Fire the request and return; waiting here froze
    # sync.sh for the whole ~20s engine restart.
    as_target "${env_args[@]}" timeout 5 qs ipc --id "$shell_id" call wallpapers reloadShell >/dev/null 2>&1 &
    echo "$PROG: quickshell theme reload requested (instance $shell_id)"
else
    echo "$PROG: no running shell; starting one from $shell_config"
    as_target "${env_args[@]}" qs -n -p "$shell_config" >/dev/null 2>&1 &
    disown 2>/dev/null || true
fi
