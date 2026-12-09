#!/usr/bin/env bash
# Regression test for scripts/gui-env.sh: X11 clients must get a usable
# DISPLAY even when the invoking shell inherited a stale one.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0

# 1. No DISPLAY in the environment -> helper must supply one.
out=$(env -u DISPLAY -u XAUTHORITY bash -c \
    'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DISPLAY:-}"')
if [[ ! "$out" =~ ^:[0-9]+$ ]]; then
    echo "FAIL: expected a :<number> DISPLAY fallback, got '${out}'" >&2
    fail=1
else
    echo "PASS: DISPLAY fallback = $out"
fi

# 2. A stale DISPLAY (no user-owned socket) must be replaced, not trusted.
#    :99 is used because :0 is a live socket on this machine.
out=$(env DISPLAY=:99 bash -c \
    'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DISPLAY:-}"')
if [[ ! "$out" =~ ^:[0-9]+$ ]] || [[ "$out" == ":99" ]]; then
    echo "FAIL: stale DISPLAY was not replaced: '${out}'" >&2
    fail=1
else
    echo "PASS: stale DISPLAY replaced with $out"
fi

# 2b. A host-qualified DISPLAY (remote X server) must be left alone.
out=$(env DISPLAY=remote-host:0 bash -c \
    'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DISPLAY:-}"')
if [[ "$out" != "remote-host:0" ]]; then
    echo "FAIL: remote DISPLAY was overwritten: '${out}'" >&2
    fail=1
else
    echo "PASS: remote DISPLAY preserved"
fi

# 2c. A stale Xvfb inherited from the shell is live and user-owned, so the
#     old "live socket owned by me" check trusted it. Xwayland must win.
if [[ "$(id -u)" == 1000 && -n "$(pgrep -x Xwayland 2>/dev/null)" ]]; then
    out=$(env DISPLAY=:103 bash -c \
        'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DISPLAY:-}"')
    if [[ "$out" == ":103" || ! "$out" =~ ^:[0-9]+$ ]]; then
        echo "FAIL: stale Xvfb display was not replaced: '${out}'" >&2
        fail=1
    else
        echo "PASS: stale Xvfb display replaced with $out"
    fi

    # 2d. XAUTHORITY must come from the live Xwayland, not from the caller.
    out=$(env DISPLAY=:103 XAUTHORITY=/tmp/end4pc-fake-cookie bash -c \
        'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${XAUTHORITY:-}"')
    if [[ "$out" != "$HOME/.Xauthority" ]]; then
        echo "FAIL: stale XAUTHORITY was not replaced: '${out}'" >&2
        fail=1
    else
        echo "PASS: stale XAUTHORITY replaced with $out"
    fi
else
    echo "SKIP: no live Xwayland session for stale-display tests"
fi

# 3. Malformed D-Bus address must be repaired for Electron apps.
out=$(env DBUS_SESSION_BUS_ADDRESS='garbage' bash -c \
    'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DBUS_SESSION_BUS_ADDRESS:-}"')
if [[ "$out" != unix:path=/run/user/*/bus ]]; then
    echo "FAIL: expected a unix:path session bus, got '${out}'" >&2
    fail=1
else
    echo "PASS: DBUS address = $out"
fi

# 3b. A unix:path address pointing at a missing socket must be repaired.
out=$(env DBUS_SESSION_BUS_ADDRESS='unix:path=/tmp/nonexistent-pixl-bus-test' bash -c \
    'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DBUS_SESSION_BUS_ADDRESS:-}"')
if [[ "$out" != unix:path=/run/user/*/bus ]]; then
    echo "FAIL: dead unix:path bus was kept: '${out}'" >&2
    fail=1
else
    echo "PASS: dead unix:path bus replaced with $out"
fi

# 3c. A live unix:path address must be left alone.
out=$(env DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" bash -c \
    'source scripts/gui-env.sh >/dev/null 2>&1; printf "%s" "${DBUS_SESSION_BUS_ADDRESS:-}"')
if [[ "$out" != "unix:path=/run/user/$(id -u)/bus" ]]; then
    echo "FAIL: live unix:path bus was overwritten: '${out}'" >&2
    fail=1
else
    echo "PASS: live unix:path bus preserved"
fi

exit "$fail"
