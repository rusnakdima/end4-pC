#!/usr/bin/env bash
# Contract: the theme ships and deploys a WirePlumber fragment that forces
# software volume on Bluetooth devices, so the device slider changes loudness
# even when a headset ignores AVRCP absolute volume.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
FRAGMENT="$ROOT/dots/.config/wireplumber/wireplumber.conf.d/80-end4pc-bt-software-volume.conf"

[[ -f "$FRAGMENT" ]] || fail 'WirePlumber fragment is missing'
grep -q 'bluez5.enable-hw-volume = false' "$FRAGMENT" ||
    fail 'fragment does not disable global Bluetooth hardware volume'
grep -q 'bluez5.hw-volume = \[ \]' "$FRAGMENT" ||
    fail 'fragment does not clear per-profile hardware volume'
grep -q 'device.name = "~bluez_card.\*"' "$FRAGMENT" ||
    fail 'fragment does not match Bluetooth cards'

grep -q 'install_wireplumber_config' "$ROOT/install.sh" ||
    fail 'install.sh does not deploy the fragment'
grep -q 'restart_wireplumber' "$ROOT/install.sh" ||
    fail 'install.sh does not apply the fragment at install time'
grep -q -- '--no-audio-restart' "$ROOT/install.sh" ||
    fail 'install.sh has no --no-audio-restart opt-out'

grep -q 'wireplumber.conf.d' "$ROOT/sync.sh" ||
    fail 'sync.sh does not deploy the fragment'
grep -q 'systemctl --user restart wireplumber' "$ROOT/sync.sh" ||
    fail 'sync.sh does not restart WirePlumber'
grep -q 'wp_changed' "$ROOT/sync.sh" ||
    fail 'sync.sh restarts WirePlumber even when the fragment did not change'
grep -q -- '--no-audio-restart' "$ROOT/sync.sh" ||
    fail 'sync.sh has no --no-audio-restart opt-out'

[[ -x "$ROOT/scripts/diagnostics/check-bt-volume.sh" ]] ||
    fail 'Bluetooth volume diagnostic is missing or not executable'

bash -n "$ROOT/install.sh" || fail 'install.sh has a syntax error'
bash -n "$ROOT/sync.sh" || fail 'sync.sh has a syntax error'
bash -n "$ROOT/scripts/diagnostics/check-bt-volume.sh" || fail 'diagnostic has a syntax error'

echo 'PASS: Bluetooth software-volume contract'
