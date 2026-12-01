#!/usr/bin/env bash
# Demonstrate the session-health watchdog without touching the live session.
#
# The guard itself is the real scripts/lock/end4pc-lock-guard running against an
# isolated XDG_RUNTIME_DIR, a fake /proc, and PATH shims for qs/hyprctl/systemd.
# No compositor, shell, lock or Hyprland config in the live session is changed.
#
#   Scenario 1  a compositor crash leaves a dead instance; the shell is bound
#               to it -> the watchdog restarts it against the live instance.
#   Scenario 2  a reload while locked loses the lock surface -> the watchdog
#               restores the lock and clears Hyprland's crash screen.
#   Scenario 3  the real theme QML reads Hyprland data with a stale vs live
#               signature (0 windows vs N windows).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
GUARD="$ROOT/scripts/lock/end4pc-lock-guard"
TMP="$(mktemp -d /tmp/opencode/end4-health-demo.XXXXXX)"
DETECTOR="$ROOT/tests/shell-tests/tst_zz_health_demo.qml"
cleanup() {
    [[ -n "${demo_pid:-}" ]] && kill "$demo_pid" 2>/dev/null || true
    [[ -f "$TMP/stop" ]] || touch "$TMP/stop"
    if [[ "${KEEP_DEMO:-0}" == "1" ]]; then
        echo "demo artifacts kept in $TMP" >&2
        return
    fi
    rm -rf "$TMP" "$DETECTOR"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
note() { printf '\n== %s ==\n' "$*"; }
ok() { printf '  PASS: %s\n' "$*"; }

# Real live compositor signature, read only (used for the theme data check).
LIVE_SIGNATURE="$(XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
    bash "$ROOT/scripts/hyprland/live-hypr-instance.sh" 2>/dev/null)"
[[ -n "$LIVE_SIGNATURE" ]] || fail "no live Hyprland instance found"

mkdir -p "$TMP/bin" "$TMP/proc" "$TMP/config/quickshell/end4-pC" \
    "$TMP/rt/hypr/DEAD_INSTANCE" "$TMP/rt/hypr/LIVE_INSTANCE" \
    "$TMP/fake-shell/end4-pC"

# The live instance owns a command socket; the crashed one does not.
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' \
    "$TMP/rt/hypr/LIVE_INSTANCE/.socket.sock"
echo "$$" > "$TMP/rt/hypr/LIVE_INSTANCE/hyprland.lock"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' \
    "$TMP/rt/wayland-9"
: > "$TMP/rt/end4-pC-locked"

# A fake shell whose cmdline ends in /end4-pC, so the guard's pgrep finds it.
cat > "$TMP/fake-shell/end4-pC/run.sh" <<'SH'
#!/bin/sh
echo "$HYPRLAND_INSTANCE_SIGNATURE" >> "$SIG_LOG"
while [ ! -f "$STOP_FILE" ]; do sleep 0.2; done
SH
chmod 755 "$TMP/fake-shell/end4-pC/run.sh"

start_fake_shell() {
    local signature="$1" pid
    HYPRLAND_INSTANCE_SIGNATURE="$signature" SIG_LOG="$TMP/signatures.log" \
        STOP_FILE="$TMP/stop" "$TMP/fake-shell/end4-pC/run.sh" &
    pid=$!
    echo "$pid" > "$TMP/shell-pid"
    mkdir -p "$TMP/proc/$pid"
    printf 'PATH=/bin\0HYPRLAND_INSTANCE_SIGNATURE=%s\0' "$signature" \
        > "$TMP/proc/$pid/environ"
}

cat > "$TMP/bin/pgrep" <<'SH'
#!/bin/sh
if [ -s "$PID_FILE" ]; then
    pid=$(cat "$PID_FILE")
    kill -0 "$pid" 2>/dev/null && { echo "$pid"; exit 0; }
fi
exit 1
SH
cat > "$TMP/bin/qs" <<'SH'
#!/bin/sh
if [ "$1" = "list" ]; then exit 0; fi
if [ "$3" = "ipc" ] && [ "$5" = "lock" ]; then
    cat "$STATUS_FILE" 2>/dev/null || echo unlocked
fi
exit 0
SH
cat > "$TMP/bin/hyprctl" <<'SH'
#!/bin/sh
echo "hyprctl $*" >> "$HYPRCTL_LOG"
exit 0
SH
# The real guard starts the shell through systemd-run. The shim replays that
# start with a fake shell so no live scope or process is touched.
cat > "$TMP/bin/systemd-run" <<'SH'
#!/bin/sh
signature="$HYPRLAND_INSTANCE_SIGNATURE"
HYPRLAND_INSTANCE_SIGNATURE="$signature" SIG_LOG="$SIG_LOG" \
    STOP_FILE="$STOP_FILE" "$FAKE_SHELL" &
pid=$!
echo "$pid" > "$PID_FILE"
mkdir -p "$FAKE_PROC/$pid"
printf 'PATH=/bin\0HYPRLAND_INSTANCE_SIGNATURE=%s\0' "$signature" \
    > "$FAKE_PROC/$pid/environ"
echo locked-secure > "$STATUS_FILE"
exit 0
SH
cat > "$TMP/bin/systemctl" <<'SH'
#!/bin/sh
exit 0
SH
chmod 755 "$TMP/bin/"*

common_env=(
    PATH="$TMP/bin:$PATH"
    XDG_RUNTIME_DIR="$TMP/rt"
    XDG_CONFIG_HOME="$TMP/config"
    END4PC_PROC_ROOT="$TMP/proc"
    END4PC_LOCK_GUARD_LOG="$TMP/guard.log"
    END4PC_LOCK_GUARD_POLL=0.2
    END4PC_LOCK_GUARD_RETRY=1
    END4PC_STOP_WAIT=0.2
    PID_FILE="$TMP/shell-pid"
    STATUS_FILE="$TMP/status"
    HYPRCTL_LOG="$TMP/hyprctl.log"
    SIG_LOG="$TMP/signatures.log"
    STOP_FILE="$TMP/stop"
    FAKE_SHELL="$TMP/fake-shell/end4-pC/run.sh"
    FAKE_PROC="$TMP/proc"
)
echo unlocked > "$TMP/status"
: > "$TMP/hyprctl.log"
: > "$TMP/signatures.log"

note "Scenario 1: compositor crash while unlocked"
start_fake_shell DEAD_INSTANCE
env "${common_env[@]}" python3 "$GUARD" &
demo_pid=$!
for _ in $(seq 1 60); do
    grep -q 'shell bound to stale Hyprland instance' "$TMP/guard.log" 2>/dev/null && break
    sleep 0.1
done
grep -q 'shell bound to stale Hyprland instance' "$TMP/guard.log" ||
    fail "guard did not detect the dead-instance binding"
grep -q '^LIVE_INSTANCE$' "$TMP/signatures.log" ||
    fail "replacement shell was not started against the live instance"
ok "dead instance detected; shell restarted with LIVE_INSTANCE"

kill "$demo_pid" 2>/dev/null || true
wait "$demo_pid" 2>/dev/null || true
unset demo_pid
: > "$TMP/guard.log"
: > "$TMP/hyprctl.log"
echo OLD_INSTANCE > "$TMP/rt/end4-pC-locked"
echo locked-insecure > "$TMP/status"

note "Scenario 2: reload while locked loses the lock surface"
env "${common_env[@]}" python3 "$GUARD" &
demo_pid=$!
for _ in $(seq 1 60); do
    grep -q 'clear_crashed_lockscreen' "$TMP/hyprctl.log" 2>/dev/null && break
    sleep 0.1
done
grep -q 'carrying lock marker' "$TMP/guard.log" ||
    fail "lock marker was not carried to the live instance"
[[ "$(cat "$TMP/rt/end4-pC-locked")" == "LIVE_INSTANCE" ]] ||
    fail "lock marker does not match the live instance"
grep -q 'clear_crashed_lockscreen' "$TMP/hyprctl.log" ||
    fail "Hyprland crash screen was not cleared"
ok "lock restored against the live instance; crash screen cleared"

kill "$demo_pid" 2>/dev/null || true
wait "$demo_pid" 2>/dev/null || true
unset demo_pid

note "Scenario 3: real theme data with stale vs live signature"
cat > "$DETECTOR" <<'QML'
import QtQuick
import QtTest
import qs.services

TestCase {
    name: "HealthDemo"
    when: true
    function test_health_demo() {
        for (let i = 0; i < 40 && HyprlandData.windowList.length === 0; ++i) wait(100);
        console.log("HEALTHDEMO windows=" + HyprlandData.windowList.length);
        verify(true);
    }
}
QML
for signature in DEAD_INSTANCE LIVE_INSTANCE; do
    [[ "$signature" == "LIVE_INSTANCE" ]] && sig="$LIVE_SIGNATURE" || sig="$signature"
    output=$(cd "$ROOT" && HYPRLAND_INSTANCE_SIGNATURE="$sig" \
        WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-2}" QT_QPA_PLATFORM=wayland \
        QUICKSHELL_TEST_FILES=tst_zz_health_demo.qml timeout 25 \
        qs -p tests/shell-tests 2>&1)
    count=$(grep -oE 'HEALTHDEMO windows=[0-9]+' <<< "$output" | tail -1 | cut -d= -f2)
    printf '  theme with %-14s -> windows=%s\n' "$signature" "${count:-unavailable}"
    if [[ "$signature" == "DEAD_INSTANCE" ]]; then
        [[ "${count:-0}" -eq 0 ]] || fail "stale signature unexpectedly had window data"
    else
        [[ "${count:-0}" -gt 0 ]] || fail "live signature did not restore window data"
    fi
done
ok "real theme QML loses data on a dead instance and recovers on the live one"

printf '\nPASS: session health demonstration\n'
