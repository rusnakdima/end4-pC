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

    # Both choices stay labelled so the selector is discoverable.
    grep -q 'Translation.tr("Password")' "$f" || fail "$f has no labelled Password button"
    grep -q 'Translation.tr("PIN")' "$f" || fail "$f has no labelled PIN button"
done

# II: one always-visible cyclic toggle replaces the old two-button selector.
grep -q 'id: modeToggle' "$II" || fail "II has no cyclic Password/PIN toggle"
grep -q 'buttonText: root.pinMode ? Translation.tr("Password") : Translation.tr("PIN")' "$II" || \
    fail "II toggle does not show the cyclic Password/PIN label"
grep -q 'root.setMethod(root.pinMode' "$II" || \
    fail "II toggle does not switch methods on click"

# Waffle: the selector row is explicitly always visible.
grep -qE 'visible:[[:space:]]*true' "$WAFFLE" || fail "Waffle selector row is not always visible"

echo "PASS: TPM PIN lock UI contract"
