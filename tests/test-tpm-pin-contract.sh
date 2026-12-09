#!/usr/bin/env bash
# Contract test: the PIN method is a separate PAM path and its text never
# reaches the keyring unlock script.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LC="$ROOT/modules/common/panels/lock/LockContext.qml"
LS="$ROOT/modules/common/panels/lock/LockScreen.qml"
fail() { echo "FAIL: $*" >&2; exit 1; }

grep -q 'enum AuthMethodEnum { Password, Pin }' "$LC" || fail "no Password/Pin auth method enum"
# QML enums must be referenced by type name; an unqualified reference throws
# at runtime and silently aborts tryUnlock() before pam.start().
if grep -qP '(?<!LockContext\.)AuthMethodEnum\.' "$LC"; then
    fail "unqualified AuthMethodEnum reference would break unlock"
fi
grep -q 'property var authMethod: LockContext.AuthMethodEnum.Password' "$LC" || fail "authMethod default is not Password"
grep -q 'property string pinText: ""' "$LC" || fail "pinText is missing"
grep -q 'function tryPinUnlock(' "$LC" || fail "tryPinUnlock() is missing"
grep -q 'id: pinPam' "$LC" || fail "pinPam PamContext is missing"
grep -q 'config: "pin.conf"' "$LC" || fail "pinPam does not use pin.conf"

pin_block="$(awk '/id: pinPam/{found=1} found{print} found && /^    }/{exit}' "$LC")"
[[ -n "$pin_block" ]] || fail "pinPam block not found"

# The PIN response is consumed: sent to PAM, then cleared immediately.
pin_body="$(awk '/onPamMessage:/{found=1} found{print} found && /^        \}/{exit}' <<<"$pin_block")"
[[ -n "$pin_body" ]] || fail "pinPam onPamMessage handler not found"
grep -q 'respond(root.pinText)' <<<"$pin_body" || fail "PIN text is not sent to PAM"
grep -q 'root.pinText = ""' <<<"$pin_body" || fail "PIN text is not cleared after use"

# A failed PIN returns to the password method and reports failure.
pin_done="$(awk '/onCompleted:/{found=1} found{print} found && /^        \}/{exit}' <<<"$pin_block")"
[[ -n "$pin_done" ]] || fail "pinPam onCompleted handler not found"
grep -q 'AuthMethodEnum.Password' <<<"$pin_done" || fail "failed PIN does not fall back to Password"
grep -q 'showFailure = true' <<<"$pin_done" || fail "failed PIN does not report failure"

# The keyring must only ever receive the account password.
keyring="$(grep 'root.unlockKeyring();' "$LS" || true)"
[[ -n "$keyring" ]] || fail "keyring unlock call not found"
grep -q 'authMethod === LockContext.AuthMethodEnum.Password' <<<"$keyring" || \
    fail "keyring unlock is not guarded by the Password auth method"

echo "PASS: TPM PIN lock contract"
