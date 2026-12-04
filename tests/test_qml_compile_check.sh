#!/usr/bin/env bash
# Regression for tests/qml-compile-check.sh: a syntax error and an unknown
# property must fail the gate, not be filtered out as harmless warnings.
#
# Run:  bash tests/test_qml_compile_check.sh
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$SCRIPT_DIR/tests/qml-compile-check.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/syntax.qml" <<'QML'
pragma ComponentBehavior: Bound
import QtQuick
Item {
    function openPath(path: string, label?: string): void {}
}
QML

cat > "$tmp/property.qml" <<'QML'
pragma ComponentBehavior: Bound
import QtQuick
Item {
    Text { selectByMouse: true }
}
QML

# Quickshell exports its compositor types via `exports:` entries in .qmltypes.
# They must be recognised as known names, not reported as missing imports.
cat > "$tmp/quickshell_type.qml" <<'QML'
import QtQuick
import Quickshell.Hyprland
Item { HyprlandFocusGrab { active: false } }
QML

out="$tmp/out"
if bash "$CHECK" "$tmp/syntax.qml" "$tmp/property.qml" > "$out" 2>&1; then
    printf 'FAIL: qml-compile-check accepted broken QML\n' >&2
    cat "$out" >&2
    exit 1
fi

fail=0
for needle in syntax.qml property.qml; do
    if grep -Fq "$needle" "$out"; then
        printf '  OK   %s rejected by the compile gate\n' "$needle"
    else
        printf 'FAIL: %s missing from gate output\n' "$needle" >&2
        fail=1
    fi
done

if bash "$CHECK" "$tmp/quickshell_type.qml" > "$out" 2>&1; then
    printf '  OK   Quickshell export types are accepted by the compile gate\n'
else
    printf 'FAIL: compile gate rejected a Quickshell export type\n' >&2
    cat "$out" >&2
    fail=1
fi
exit "$fail"
