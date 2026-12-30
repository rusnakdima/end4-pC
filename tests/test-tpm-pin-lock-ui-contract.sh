#!/usr/bin/env bash
# Contract test: both lock surfaces expose an always-visible Password/PIN
# selector and route input to the correct PAM path.
#
# lock.security.pin.enabled defaults to false. It must never hide the
# selector: a fresh profile needs a reachable way to switch to PIN mode,
# while password continues to work by default.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

II="$ROOT/modules/ii/lock/LockSurface.qml"
WAFFLE="$ROOT/modules/waffle/lock/WaffleLock.qml"

for f in "$WAFFLE" "$II"; do
    [[ -f "$f" ]] || fail "$f is missing"
    grep -q 'property bool pinMode' "$f" || fail "$f has no pinMode state"
    grep -q 'tryPinUnlock(' "$f" || fail "$f does not submit PIN input"
    grep -q 'context.pinText' "$f" || fail "$f does not bind the field to pinText"
    grep -q 'RegularExpressionValidator' "$f" || fail "$f has no numeric PIN validator"
    grep -qE 'Translation\.tr\("[^"]*PIN' "$f" || fail "$f has no PIN placeholder"

    # The selector must be shown on the first lock-screen display regardless
    # of whether a PIN has been enrolled (the flag defaults to false).
    if grep -qE '(active|visible):[[:space:]]*Config\.options\.lock\.security\.pin\.enabled' "$f"; then
        fail "$f gates the PIN selector on lock.security.pin.enabled"
    fi

done

# Waffle: both choices stay labelled and the selector row is always visible.
grep -q 'Translation.tr("Password")' "$WAFFLE" || fail "Waffle has no labelled Password button"
grep -q 'Translation.tr("PIN")' "$WAFFLE" || fail "Waffle has no labelled PIN button"
grep -qE 'visible:[[:space:]]*true' "$WAFFLE" || fail "Waffle selector row is not always visible"

# II: one always-visible cyclic toggle sits inside the unified password
# block (same layout as the SDDM greeter field) and is labelled for
# accessibility. It stays icon-only, like SDDM.
grep -q 'id: modeToggle' "$II" || fail "II has no cyclic Password/PIN toggle"
grep -q 'root.setMethod(root.pinMode' "$II" || \
    fail "II toggle does not switch methods on click"
grep -q 'Translation.tr("Switch to password")' "$II" || \
    fail "II toggle has no accessible Password label"
grep -q 'Translation.tr("Switch to PIN")' "$II" || \
    fail "II toggle has no accessible PIN label"
awk '/id: passwordBlock/,/^        }$/' "$II" | grep -q 'id: modeToggle' || \
    fail "II mode toggle is not inside the password block"

echo "PASS: TPM PIN lock UI contract"
