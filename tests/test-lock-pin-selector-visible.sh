#!/usr/bin/env bash
# Regression: the II lock screen's Password/PIN selector lives inside the
# same pill block as the field and submit arrow, matching the SDDM greeter.
#
# It is an icon-only cyclic toggle showing the mode a click switches to.
# Accessibility carries the spoken "Switch to PIN/password" label.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
F="$ROOT/modules/ii/lock/LockSurface.qml"
fail() { echo "FAIL: $*" >&2; exit 1; }

# One cyclic icon toggle showing the target mode, not two separate buttons.
grep -q 'id: modeToggle' "$F" || fail "no cyclic Password/PIN toggle"
grep -q 'text: root.pinMode ? "password" : "pin"' "$F" || \
    fail "toggle does not show the cyclic Password/PIN icon"
grep -q 'Accessible.name: root.pinMode' "$F" || \
    fail "toggle has no accessible switch label"
grep -q 'Translation.tr("Switch to password")' "$F" || \
    fail "toggle has no accessible password label"
grep -q 'Translation.tr("Switch to PIN")' "$F" || \
    fail "toggle has no accessible PIN label"
if grep -q 'buttonText:' "$F"; then
    fail "lock password block should stay icon-only like the SDDM field"
fi
grep -q 'root.setMethod(root.pinMode' "$F" || \
    fail "toggle click does not switch between password and PIN"
[[ "$(grep -c 'LockContext.AuthMethodEnum' "$F")" -ge 2 ]] || \
    fail "toggle does not cover both password and PIN methods"
# No second independent selector button remains.
[[ "$(grep -c 'id: modeToggle' "$F")" -eq 1 ]] || fail "expected exactly one mode toggle"

# The toggle must be on screen at the first display. A fresh profile has
# lock.security.pin.enabled = false, so that flag must not gate visibility.
if grep -qE '(active|visible):[[:space:]]*Config\.options\.lock\.security\.pin\.enabled' "$F"; then
    fail "selector is gated on lock.security.pin.enabled"
fi
grep -q 'id: modeToggle' "$F" || fail "mode toggle is missing"

# Enter and the on-screen button must share one submit path.
grep -q 'function submit()' "$F" || fail "no shared submit() function"
grep -q 'onAccepted: root.submit()' "$F" || fail "Enter does not use submit()"
grep -q 'onReleased: {' "$F" || fail "submit button has no explicit release handler"
grep -A4 'onReleased: {' "$F" | grep -q 'root.submit()' || \
    fail "submit button does not use submit()"

# The login field, mode toggle and submit arrow must live in one background
# block, with the inner field transparent (no second pill, no clipped mask).
grep -q 'id: passwordBlock' "$F" || fail "password field is not in a single block"
grep -q 'id: passwordRow' "$F" || fail "password block has no row wrapper"
grep -q 'background: Item {}' "$F" || fail "password field still paints its own background pill"
if grep -q 'width: passwordBox.width - 8' "$F"; then
    fail "stale clipped password mask is still present"
fi
BLOCK="$(awk '/id: passwordBlock/,/^        }$/' "$F")"
grep -q 'id: modeToggle' <<<"$BLOCK" || \
    fail "mode toggle is not inside the password block"
grep -q 'id: confirmButton' <<<"$BLOCK" || \
    fail "confirm button is not inside the password block"

echo 'PASS: lock PIN selector is inside the unified password block'
