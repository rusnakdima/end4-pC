#!/usr/bin/env bash
#
# The switch-user dropdown lives in the left lock toolbar as a clickable user
# pill; the duplicate button in the right button row must stay removed.
#
# Run:  bash tests/test-lock-user-switch-layout.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0
check_has() {
    if ! grep -Fq -- "$2" "$1"; then
        printf 'FAIL: %s is missing from %s\n' "$2" "$1" >&2
        fail=1
    fi
}
check_absent() {
    if grep -Fq -- "$2" "$1"; then
        printf 'FAIL: %s must be removed from %s\n' "$2" "$1" >&2
        fail=1
    fi
}

check_has modules/ii/lock/LockSurface.qml 'UserList {'
check_has modules/ii/lock/LockSurface.qml 'showSwitchUser'
check_absent modules/ii/lock/LockSurface.qml 'id: switchUserButton'
# The left pill itself opens the same dropdown, so no functionality is lost.
check_has modules/ii/lock/UserList.qml 'onClicked: root.togglePopup()'
check_has modules/common/Config.qml 'property bool showSwitchUser: true'
check_has modules/ii/settings/pages/DockLockConfig.qml 'showSwitchUser'

if [[ $fail -eq 0 ]]; then
    printf '  OK   user dropdown stays in the left toolbar only\n'
fi
exit "$fail"
