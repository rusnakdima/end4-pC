#!/usr/bin/env bash
# Contract test: the TPM PIN switch is reachable from Settings.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }

grep -q 'path: "lock.security.pin.enabled"' "$ROOT/services/SettingsOptionCatalogData.qml" || \
    fail "PIN switch missing from the settings catalog"
grep -q 'root.optionSwitch("lock.security.pin.enabled")' "$ROOT/services/SettingsQuickControls.qml" || \
    fail "PIN switch has no quick control"
grep -q 'Config.options.lock.security.pin.enabled' "$ROOT/modules/ii/settings/pages/DockLockConfig.qml" || \
    fail "PIN switch missing from the Dock & Lock page"
grep -q 'TPM PIN' "$ROOT/README.md" || fail "TPM PIN is not documented"

echo "PASS: TPM PIN settings contract"
