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

# The selector must be on screen at the first display. A fresh profile has
# lock.security.pin.enabled = false, so that flag must not gate visibility.
if grep -qE '(active|visible):[[:space:]]*Config\.options\.lock\.security\.pin\.enabled' "$F"; then
    fail "selector is gated on lock.security.pin.enabled"
fi
grep -qE 'active:[[:space:]]*true' "$F" || fail "selector Loader is not always active"
grep -qE 'visible:[[:space:]]*true' "$F" || fail "selector Loader is not always visible"

# Enter and the on-screen button must share one submit path.
grep -q 'function submit()' "$F" || fail "no shared submit() function"
grep -q 'onAccepted: root.submit()' "$F" || fail "Enter does not use submit()"
grep -q 'onReleased: {' "$F" || fail "submit button has no explicit release handler"
grep -A4 'onReleased: {' "$F" | grep -q 'root.submit()' || fail "submit button does not use submit()"
[[ "$(grep -c 'root.setMethod(LockContext.AuthMethodEnum' "$F")" -ge 2 ]] || \
    fail "both method buttons must use the explicit click path"

echo "PASS: lock PIN selector is visibly labelled"
