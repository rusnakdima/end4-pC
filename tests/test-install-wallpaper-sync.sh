#!/usr/bin/env bash
# Contract test: the wallpaper-sync hook is portable and its "preserve existing
# script" branch actually compares two different paths.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail() { echo "FAIL: $*" >&2; exit 1; }
INSTALL="$ROOT/install.sh"

# 1. No self-comparison: the deployed path and the source must differ.
if grep -q 'sddm-wallpaper-sync.sh" != "$sync_dest"' "$INSTALL"; then
    fail 'preserve branch compares the destination with itself'
fi

# 2. No developer-specific home baked into the embedded hook.
if grep -q '/home/dmitriy' "$INSTALL"; then
    fail 'embedded wallpaper sync hardcodes a developer home'
fi

# 3. The hook derives the home from the resolved target.
grep -q 'TARGET_HOME' "$INSTALL" ||
    fail 'wallpaper sync does not use TARGET_HOME'

# 4. The root-executed helper lives in a root-owned location, never in the
#    user's writable theme config directory.
grep -q 'local sync_dest="/usr/local/lib/end4pc/sddm-wallpaper-sync.sh"' "$INSTALL" ||
    fail 'wallpaper sync helper is not installed to the root-owned path'
if grep -q 'sync_dest="$TARGET_HOME/.config/ii-sddm-theme/sddm-wallpaper-sync.sh"' "$INSTALL"; then
    fail 'wallpaper sync helper is still installed into the user-writable config dir'
fi
grep -qF '$ELEVATE install -m 755 -o root -g root "$tmp" "$sync_dest"' "$INSTALL" ||
    fail 'wallpaper sync helper is not installed root-owned'
grep -q 'sddm_hook="/usr/local/lib/end4pc/sddm-wallpaper-sync.sh"' "$ROOT/sync.sh" ||
    fail 'sync.sh does not reference the root-owned wallpaper sync helper'

echo 'PASS: portable wallpaper sync hook contract'
