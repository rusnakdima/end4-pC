#!/usr/bin/env bash
# Health check for the live end4-pC shell session.
#
# Incident 2026-12-11: manually relaunched Quickshell instances lacked
# HYPRLAND_INSTANCE_SIGNATURE, so the shell ran but could not track
# Hyprland: both monitors showed workspace 1, the launcher showed no
# workspaces, and Alt+Tab (windowSwitcherNext) did nothing.
#
# Checks: exactly one shell instance; its env signature matches the
# live Hyprland socket; IPC answers; key global shortcuts (Alt+Tab
# window switcher, voice assistant) are registered; monitors report
# distinct active workspaces; the instance log shows no stale-socket
# warning since launch.
#
# Usage:
#   health-check.sh          report only (exit 1 when unhealthy)
#   health-check.sh --fix    additionally restart the shell through
#                            quickshell-launch.sh --restart, unless the
#                            session is locked or a fix ran < 30 min ago
set -uo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config_path="${QS_CONFIG_PATH:-$HOME/.config/quickshell/end4-pC}"
fix=0
case "${1:-}" in
    --fix) fix=1 ;;
    "") ;;
    *) echo "health-check: unknown option: $1" >&2; exit 2 ;;
esac

runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export XDG_RUNTIME_DIR="$runtime_dir"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"

failures=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

live_signature() {
    local best="" d pid
    for d in "$runtime_dir"/hypr/*; do
        [[ -S "$d/.socket.sock" ]] || continue
        pid=""
        [[ -f "$d/hyprland.lock" ]] && pid="$(cat "$d/hyprland.lock" 2>/dev/null || true)"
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

shell_pattern='(^|/)qs .*(-c end4-pC|-p [^[:space:]]*/end4-pC)( |$)'
signature="$(live_signature)"
pids="$(pgrep -f "$shell_pattern" 2>/dev/null || true)"
pid_count="$(printf '%s' "$pids" | grep -c . || true)"
shell_pid="$(printf '%s\n' "$pids" | head -1)"

run_checks() {
    failures=0
    if [[ "$pid_count" -eq 1 ]]; then
        pass "exactly one quickshell instance (pid $shell_pid)"
    else
        fail "expected exactly 1 quickshell instance, found $pid_count"
        return
    fi

    env_signature="$(tr '\0' '\n' < "/proc/$shell_pid/environ" 2>/dev/null \
        | sed -n 's/^HYPRLAND_INSTANCE_SIGNATURE=//p' | head -1)"
    if [[ -n "$signature" && "$env_signature" == "$signature" ]]; then
        pass "HYPRLAND_INSTANCE_SIGNATURE matches the live socket"
    else
        fail "shell signature '${env_signature:-<missing>}' != live '${signature:-<none>}' (workspaces/Alt+Tab break)"
    fi

    shell_id=""
    if [[ -x "$config_path/scripts/hyprland/live-shell-id.sh" ]]; then
        shell_id="$(bash "$config_path/scripts/hyprland/live-shell-id.sh" \
            "$config_path/shell.qml" 2>/dev/null || true)"
    fi
    if [[ -n "$shell_id" ]] \
        && timeout 5 qs ipc --id "$shell_id" call voiceAssistant status 2>/dev/null | grep -q '"state"'; then
        pass "shell IPC answers (instance $shell_id)"
    else
        fail "shell IPC does not answer"
    fi

    globals="$(hyprctl globalshortcuts 2>/dev/null || true)"
    for name in windowSwitcherNext voiceAssistantToggle; do
        if printf '%s' "$globals" | grep -q "quickshell:$name"; then
            pass "global shortcut quickshell:$name registered"
        else
            fail "global shortcut quickshell:$name not registered"
        fi
    done

    monitor_ws="$(hyprctl monitors -j 2>/dev/null \
        | python3 -c 'import json,sys
try:
    ms = json.load(sys.stdin)
    ids = [m.get("activeWorkspace", {}).get("id") for m in ms]
    print(len(ids), len(set(ids)))
except Exception:
    print(0, 0)' 2>/dev/null || echo "0 0")"
    if [[ "$monitor_ws" == "$(echo "$monitor_ws" | awk '{print $1" "$1}')" && "$monitor_ws" != "0 0" ]]; then
        pass "monitors report distinct active workspaces ($monitor_ws)"
    else
        fail "monitors do not report distinct active workspaces ($monitor_ws)"
    fi

    log_file=""
    if [[ -n "$shell_id" ]]; then
        log_file="$runtime_dir/quickshell/by-id/$shell_id/log.qslog"
    fi
    if [[ -n "$log_file" && -f "$log_file" ]] \
        && strings "$log_file" 2>/dev/null | grep -q "has no live .socket.sock"; then
        fail "instance log shows the stale Hyprland socket warning since launch"
    else
        pass "instance log clean (no stale Hyprland socket warning)"
    fi
}

echo "== end4pc-shell-health: signature=${signature:-<none>} =="
run_checks

if [[ "$failures" -gt 0 ]]; then
    echo "== end4pc-shell-health: $failures check(s) failed =="
    if [[ "$fix" -eq 1 ]]; then
        locked=""
        if [[ -n "${shell_id:-}" ]]; then
            locked="$(timeout 5 qs ipc --id "$shell_id" call lock status 2>/dev/null || true)"
        fi
        state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/end4pc"
        last_fix_file="$state_dir/health-last-fix"
        now="$(date +%s)"
        last_fix=0
        [[ -f "$last_fix_file" ]] && last_fix="$(cat "$last_fix_file" 2>/dev/null || echo 0)"
        if [[ "$locked" == locked* ]]; then
            echo "INFO: session locked — refusing to restart the shell"
        elif [[ "$last_fix" =~ ^[0-9]+$ ]] && [[ $((now - last_fix)) -lt 1800 ]]; then
            echo "INFO: last auto-fix < 30 min ago — cooldowned, not restarting again"
        else
            echo "INFO: restarting shell through the env-correct launcher"
            mkdir -p "$state_dir" || true
            echo "$now" > "$last_fix_file" 2>/dev/null || true
            bash "$config_path/scripts/quickshell-launch.sh" --restart \
                > /tmp/end4pc-shell-health-restart.log 2>&1 &
            sleep 12
            pids="$(pgrep -f "$shell_pattern" 2>/dev/null || true)"
            pid_count="$(printf '%s' "$pids" | grep -c . || true)"
            shell_pid="$(printf '%s\n' "$pids" | head -1)"
            echo "== re-check after fix =="
            run_checks
            if [[ "$failures" -eq 0 ]]; then
                echo "== end4pc-shell-health: healed =="
                exit 0
            fi
            echo "== end4pc-shell-health: still unhealthy after fix =="
        fi
    fi
    exit 1
fi

echo "== end4pc-shell-health: all checks passed =="
exit 0
