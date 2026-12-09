#!/usr/bin/env bash
# Contract test: both lock surfaces expose a Password/PIN selector and route
# input to the correct PAM path.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

for f in "$ROOT/modules/waffle/lock/WaffleLock.qml" "$ROOT/modules/ii/lock/LockSurface.qml"; do
    [[ -f "$f" ]] || fail "$f is missing"
    grep -q 'property bool pinMode' "$f" || fail "$f has no pinMode state"
    grep -q 'lock.security.pin.enabled' "$f" || fail "$f does not gate the PIN selector on config"
    grep -q 'tryPinUnlock(' "$f" || fail "$f does not submit PIN input"
    grep -q 'context.pinText' "$f" || fail "$f does not bind the field to pinText"
    grep -q 'RegularExpressionValidator' "$f" || fail "$f has no numeric PIN validator"
    grep -qE 'Translation\.tr\("[^"]*PIN' "$f" || fail "$f has no PIN placeholder"
done

echo "PASS: FIDO2 PIN lock UI contract"
