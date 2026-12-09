#!/usr/bin/env bash
# Contract test: the FIDO2 PIN switch is reachable from Settings.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

grep -q 'path: "lock.security.pin.enabled"' "$ROOT/services/SettingsOptionCatalogData.qml" || \
    fail "PIN switch missing from the settings catalog"
grep -q 'root.optionSwitch("lock.security.pin.enabled")' "$ROOT/services/SettingsQuickControls.qml" || \
    fail "PIN switch has no quick control"
grep -q 'Config.options.lock.security.pin.enabled' "$ROOT/modules/ii/settings/pages/DockLockConfig.qml" || \
    fail "PIN switch missing from the Dock & Lock page"
grep -q 'FIDO2 PIN' "$ROOT/README.md" || fail "FIDO2 PIN is not documented"

echo "PASS: FIDO2 PIN settings contract"
