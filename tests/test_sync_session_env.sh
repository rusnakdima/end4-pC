#!/usr/bin/env bash
# Unit test for scripts/hyprland/sync-session-env.sh: the live display values
# must be resolved and exported even when the caller's environment is stale.
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script="$repo/scripts/hyprland/sync-session-env.sh"
fail=0

if [[ ! -f "$script" ]]; then
    echo "FAIL: missing $script" >&2
    exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts/hyprland" "$tmp/bin" "$tmp/rt"
cp "$script" "$tmp/scripts/hyprland/sync-session-env.sh"

cat > "$tmp/scripts/gui-env.sh" <<'SH'
# Test double for the real helper: expose a known display environment.
if [[ -z "${FAKE_NO_DISPLAY:-}" ]]; then DISPLAY=:7; export DISPLAY; fi
if [[ -z "${FAKE_NO_XAUTH:-}" ]]; then XAUTHORITY=/tmp/fake-xauth; export XAUTHORITY; fi
WAYLAND_DISPLAY=wayland-7; export WAYLAND_DISPLAY
if [[ -n "${FAKE_STALE_DESKTOP:-}" ]]; then
    XDG_CURRENT_DESKTOP=KDE; export XDG_CURRENT_DESKTOP
    XDG_SESSION_TYPE=unspecified; export XDG_SESSION_TYPE
else
    XDG_CURRENT_DESKTOP=Hyprland; export XDG_CURRENT_DESKTOP
    XDG_SESSION_TYPE=wayland; export XDG_SESSION_TYPE
fi
DBUS_SESSION_BUS_ADDRESS=unix:path=/tmp/fake-bus; export DBUS_SESSION_BUS_ADDRESS
SH

cat > "$tmp/scripts/hyprland/live-hypr-instance.sh" <<'SH'
#!/usr/bin/env bash
[[ -n "${FAKE_NO_SIG:-}" ]] && exit 0
printf 'sig-test\n'
SH
chmod +x "$tmp/scripts/hyprland/live-hypr-instance.sh"

cat > "$tmp/bin/dbus-update-activation-environment" <<'SH'
#!/usr/bin/env bash
printf 'dbus %s\n' "$*" >> "$CAPTURE"
[[ -n "${FAKE_DBUS_FAIL:-}" ]] && exit 1
exit 0
SH
cat > "$tmp/bin/systemctl" <<'SH'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >> "$CAPTURE"
exit 0
SH
chmod +x "$tmp/bin/dbus-update-activation-environment" "$tmp/bin/systemctl"

run_env() {
    env -u DISPLAY -u XAUTHORITY -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY \
        CAPTURE="$tmp/capture" PATH="$tmp/bin:$PATH" XDG_RUNTIME_DIR="$tmp/rt" "$@"
}

: > "$tmp/capture"
if ! run_env bash "$tmp/scripts/hyprland/sync-session-env.sh"; then
    echo "FAIL: script exited non-zero" >&2
    fail=1
fi

dbus_line=$(grep '^dbus ' "$tmp/capture" | head -1)
systemctl_line=$(grep '^systemctl ' "$tmp/capture" | head -1)
if [[ "$dbus_line" != *'--systemd'* ]]; then
    echo "FAIL: dbus update missing '--systemd': $dbus_line" >&2
    fail=1
fi
for expected in \
    'DISPLAY=:7' \
    'WAYLAND_DISPLAY=wayland-7' \
    'XAUTHORITY=/tmp/fake-xauth' \
    'HYPRLAND_INSTANCE_SIGNATURE=sig-test' \
    'XDG_CURRENT_DESKTOP=Hyprland' \
    'XDG_SESSION_TYPE=wayland'; do
    if [[ "$dbus_line" != *"$expected"* ]]; then
        echo "FAIL: dbus update missing '$expected': $dbus_line" >&2
        fail=1
    fi
    if [[ "$systemctl_line" != *"$expected"* ]]; then
        echo "FAIL: systemd update missing '$expected': $systemctl_line" >&2
        fail=1
    fi
done

: > "$tmp/capture"
print_out=$(run_env bash "$tmp/scripts/hyprland/sync-session-env.sh" --print 2>&1) || true
if [[ "$print_out" != *'DISPLAY=:7'* || "$print_out" != *'WAYLAND_DISPLAY=wayland-7'* ]]; then
    echo "FAIL: --print did not show the resolved display values: $print_out" >&2
    fail=1
fi
if [[ -s "$tmp/capture" ]]; then
    echo "FAIL: --print modified the session environment" >&2
    fail=1
fi

print_out=$(run_env FAKE_NO_DISPLAY=1 FAKE_NO_XAUTH=1 FAKE_NO_SIG=1 \
    bash "$tmp/scripts/hyprland/sync-session-env.sh" --print 2>&1) || true
if grep -Eq '^(DISPLAY|XAUTHORITY|HYPRLAND_INSTANCE_SIGNATURE)=' <<< "$print_out"; then
    echo "FAIL: empty display values were exported: $print_out" >&2
    fail=1
fi

print_out=$(run_env FAKE_STALE_DESKTOP=1 \
    bash "$tmp/scripts/hyprland/sync-session-env.sh" --print 2>&1) || true
if ! grep -qx 'XDG_CURRENT_DESKTOP=Hyprland' <<< "$print_out" ||
   ! grep -qx 'XDG_SESSION_TYPE=wayland' <<< "$print_out"; then
    echo "FAIL: a stale desktop identity was exported: $print_out" >&2
    fail=1
fi

: > "$tmp/capture"
if ! run_env FAKE_DBUS_FAIL=1 bash "$tmp/scripts/hyprland/sync-session-env.sh" \
        >/dev/null 2>"$tmp/dbus-fail.log"; then
    echo "FAIL: a failed D-Bus update must not fail the script" >&2
    fail=1
fi
if ! grep -q '^systemctl ' "$tmp/capture"; then
    echo "FAIL: systemd update was not attempted after D-Bus failed" >&2
    fail=1
fi

exit "$fail"
