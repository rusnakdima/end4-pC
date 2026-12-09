#!/usr/bin/env bash
# Contract test: live shell reloads go through the safe IPC helper, and both
# install.sh and sync.sh use it. Killing the shell would take the session down.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
HELPER="$ROOT/scripts/hyprland/reload-shell.sh"

# 1. A dedicated helper exists and is executable.
[[ -x "$HELPER" ]] || fail 'scripts/hyprland/reload-shell.sh is missing or not executable'

# 2. It reloads via the wallpapers IPC bridge with an explicit display, and
#    never kills the running shell.
grep -q 'wallpapers reloadShell' "$HELPER" ||
    fail 'helper does not call the wallpapers reloadShell IPC method'
grep -q 'WAYLAND_DISPLAY' "$HELPER" ||
    fail 'helper does not set WAYLAND_DISPLAY for the IPC call'
grep -q 'Xwayland' "$HELPER" ||
    fail 'helper does not distinguish Xwayland from stale Xvfb sockets'
if grep -Eq 'killall|pkill[[:space:]]+(-x[[:space:]]+)?qs' "$HELPER"; then
    fail 'helper kills quickshell instead of using IPC'
fi

# 3. It refuses to touch a locked session.
grep -q 'lock status' "$HELPER" ||
    fail 'helper does not check the lock state before reloading'

# 4. Both callers delegate to it.
grep -q 'reload-shell.sh' "$ROOT/install.sh" ||
    fail 'install.sh does not reload the shell through the helper'
grep -q 'reload-shell.sh' "$ROOT/sync.sh" ||
    fail 'sync.sh does not reload the shell through the helper'

# 5. Callers honour --no-reload.
grep -q -- '--no-reload' "$ROOT/install.sh" ||
    fail 'install.sh has no --no-reload flag'
grep -q 'do_reload' "$ROOT/sync.sh" ||
    fail 'sync.sh does not gate the reload on do_reload'

# 6. A stale inherited signature must not be reused. A crashed compositor
#    leaves a newer directory without a command socket; the live one wins.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/rt/hypr/STALE" "$tmp/rt/hypr/LIVE"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' \
    "$tmp/rt/hypr/LIVE/.socket.sock"
touch "$tmp/rt/hypr/STALE/hyprland.log"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' \
    "$tmp/rt/wayland-9"
cat > "$tmp/bin/qs" <<'SH'
#!/bin/sh
echo "CALL:$* SIG=$HYPRLAND_INSTANCE_SIGNATURE DISPLAY=$WAYLAND_DISPLAY" >> "$MOCK_LOG"
if [ "$3" = "ipc" ] && [ "$5" = "lock" ]; then echo unlocked; fi
exit 0
SH
cat > "$tmp/bin/hyprctl" <<'SH'
#!/bin/sh
exit 0
SH
# No running shell in this scenario: the helper must reach the start branch.
cat > "$tmp/bin/pgrep" <<'SH'
#!/bin/sh
exit 1
SH
chmod 755 "$tmp/bin/qs" "$tmp/bin/hyprctl" "$tmp/bin/pgrep"
: > "$tmp/log"
PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/rt" WAYLAND_DISPLAY= \
    HYPRLAND_INSTANCE_SIGNATURE=STALE MOCK_LOG="$tmp/log" \
    bash "$HELPER" >/dev/null 2>&1 || true
sleep 0.3
grep -q 'SIG=LIVE' "$tmp/log" ||
    fail 'helper trusted a stale HYPRLAND_INSTANCE_SIGNATURE'
grep -q 'SIG=STALE' "$tmp/log" &&
    fail 'helper passed the stale instance signature to the IPC call'

# 7. The same resolver is available to the QML startup guard.
live_sig=$(PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/rt" \
    HYPRLAND_INSTANCE_SIGNATURE=STALE \
    bash "$ROOT/scripts/hyprland/live-hypr-instance.sh" 2>/dev/null)
[[ "$live_sig" = "LIVE" ]] ||
    fail "live-hypr-instance.sh returned '$live_sig' instead of LIVE"

# 8. A path-launched shell is found by process and addressed by instance id.
#    `qs -c end4-pC ipc show` cannot see it, and starting a second shell would
#    duplicate the lock surface and bar.
cat > "$tmp/bin/pgrep" <<'SH'
#!/bin/sh
echo 999990
exit 0
SH
cat > "$tmp/id-helper" <<'SH'
#!/bin/sh
echo DEMO_ID
SH
chmod 755 "$tmp/bin/pgrep" "$tmp/id-helper"
: > "$tmp/log"
PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/rt" WAYLAND_DISPLAY=wayland-1 \
    HYPRLAND_INSTANCE_SIGNATURE=LIVE MOCK_LOG="$tmp/log" \
    END4PC_SHELL_ID_HELPER="$tmp/id-helper" \
    HOME="$tmp/home" bash "$HELPER" >/dev/null 2>&1 || true
# The reload request is deliberately fired in the background.
sleep 0.3
grep -q 'CALL:ipc --id DEMO_ID call wallpapers reloadShell' "$tmp/log" ||
    fail 'path-launched shell was not reloaded by instance id'
grep -q 'DISPLAY=wayland-9' "$tmp/log" ||
    fail 'helper trusted a stale WAYLAND_DISPLAY'
grep -q 'starting one from' "$tmp/log" &&
    fail 'helper started a duplicate shell'

# 9. sync.sh must resolve the live compositor/shell, not inherited state.
grep -q 'live-hypr-instance.sh' "$ROOT/sync.sh" ||
    fail 'sync.sh does not resolve the live Hyprland instance'
grep -q -- '--id' "$ROOT/sync.sh" ||
    fail 'sync.sh does not address the path-launched shell by instance id'
grep -q 'qs -c end4-pC ipc show' "$ROOT/sync.sh" &&
    fail 'sync.sh still checks the path-launched shell by config name'

echo 'PASS: safe shell reload contract'
