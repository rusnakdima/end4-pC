#!/usr/bin/env bash
# Run this checkout as a second Quickshell instance, for IDE/manual testing.
#
# The live end4-pC shell runs from ~/.config/quickshell/end4-pC. Stop it first
# (session menu, or `systemctl --user stop end4pc-shell.scope`), otherwise the
# two shells draw overlapping bars and panels. A config hot reload does not
# replace this checkout copy.
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=gui-env.sh
. "$script_dir/gui-env.sh"

# QtMultimedia's Intel VAAPI path crashes the shell (iHD vaSyncSurface); this is
# the same workaround the live launcher uses.
export QT_FFMPEG_DECODING_HW_DEVICE_TYPES=,

exec qs -p "$(cd -- "$script_dir/.." && pwd)"
