#!/usr/bin/env bash
# Brightness key fallback: try the running shell first (full per-screen
# backend logic); if Quickshell is unreachable (dead, reloading, not
# started), adjust the first sysfs backlight directly by a raw step.
# Usage: brightness-fallback.sh up|down
set -uo pipefail

direction="${1:?usage: brightness-fallback.sh up|down}"
case "$direction" in
    up) ipc_action=increment ;;
    down) ipc_action=decrement ;;
    *) echo "usage: brightness-fallback.sh up|down" >&2; exit 2 ;;
esac

# $qsConfig is exported by the session (same variable the keybind
# commands use); fall back to the installed config name.
if command -v timeout >/dev/null 2>&1; then
    timeout 2 qs -c "${qsConfig:-end4-pC}" ipc call brightness "$ipc_action" >/dev/null 2>&1 && exit 0
else
    qs -c "${qsConfig:-end4-pC}" ipc call brightness "$ipc_action" >/dev/null 2>&1 && exit 0
fi

# Shell unreachable: raw sysfs step (5% of range, 1% floor). Writing the
# brightness file directly needs video-group membership, which the
# session user has; brightnessctl is avoided so no wrapper can hijack
# the device choice.
python3 - "$direction" <<'PY'
import os
import sys

direction = sys.argv[1]
step_percent = 5
root = "/sys/class/backlight"
candidates = []
for name in sorted(os.listdir(root)) if os.path.isdir(root) else []:
    base = os.path.join(root, name)
    try:
        current = int(open(os.path.join(base, "brightness")).read().strip())
        maximum = int(open(os.path.join(base, "max_brightness")).read().strip())
    except (OSError, ValueError):
        continue
    if maximum > 0:
        candidates.append((name, base, current, maximum))
if not candidates:
    sys.exit(1)

# Prefer the AMDGPU panel (the internal display on this hardware class);
# otherwise take the first usable backlight.
candidates.sort(key=lambda c: (c[0] != "amdgpu_bl1", c[0]))
_name, base, current, maximum = candidates[0]
step = max(1, round(maximum * step_percent / 100))
floor = max(1, round(maximum * 0.01))
value = current + step if direction == "up" else current - step
value = max(floor, min(maximum, value))
try:
    with open(os.path.join(base, "brightness"), "w") as fh:
        fh.write(str(value))
except OSError:
    sys.exit(1)
PY
