#!/usr/bin/env bash
# List accounts offered by the lock-screen user picker.
#
# The shared helper parses SDDM's real config precedence (including files SDDM
# loads even when they are not named *.conf) so the lock screen and greeter
# show the same accounts. Pass "true" or --all to ignore SDDM's filters.
set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
helper="$script_dir/../sddm/sddm-users.py"

if [[ ! -f "$helper" ]]; then
    echo "list-users: missing helper: $helper" >&2
    exit 1
fi

exec python3 "$helper" list "$@"
