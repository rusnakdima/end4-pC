#!/usr/bin/env bash
# Regression: the II lock screen's Password/PIN selector must be visibly
# labelled. RippleButton (ToolbarButton's base) does not paint icon.name.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
F="$ROOT/modules/ii/lock/LockSurface.qml"
fail() { echo "FAIL: $*" >&2; exit 1; }

grep -q 'buttonText: Translation.tr("Password")' "$F" || fail "Password button has no visible label"
grep -q 'buttonText: Translation.tr("PIN")' "$F" || fail "PIN button has no visible label"
if grep -q 'icon.name: "password"\|icon.name: "pin"' "$F"; then
    fail "selector still uses icon.name, which RippleButton does not paint"
fi

# Enter and the on-screen button must share one submit path.
grep -q 'function submit()' "$F" || fail "no shared submit() function"
grep -q 'onAccepted: root.submit()' "$F" || fail "Enter does not use submit()"
grep -q 'onReleased: {' "$F" || fail "submit button has no explicit release handler"
grep -A4 'onReleased: {' "$F" | grep -q 'root.submit()' || fail "submit button does not use submit()"
[[ "$(grep -c 'root.setMethod(LockContext.AuthMethodEnum' "$F")" -ge 2 ]] || \
    fail "both method buttons must use the explicit click path"

echo "PASS: lock PIN selector is visibly labelled"
