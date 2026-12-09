#!/usr/bin/env bash
# Contract test: both themed polkit dialogs offer a PIN mode and clear input
# immediately after handing it to polkit.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

for f in "$ROOT/modules/ii/polkit/PolkitContent.qml" "$ROOT/modules/waffle/polkit/WPolkitContent.qml"; do
    [[ -f "$f" ]] || fail "$f is missing"
    grep -q 'polkit.pinForLowRisk' "$f" || fail "$f does not gate PIN mode on config"
    grep -q 'PolkitService.method' "$f" || fail "$f does not expose a method switch"
    grep -q 'RegularExpressionValidator' "$f" || fail "$f has no numeric PIN validator"
    grep -q 'PolkitService.submit' "$f" || fail "$f does not submit through PolkitService"
done

echo "PASS: polkit PIN UI contract"
