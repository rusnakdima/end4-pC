#!/usr/bin/env bash
# Dropping an avatar image installs it into the avatar folder and reports the
# installed path. The helper is shared by every surface that accepts drops.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/profile/install-avatar.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ -x "$SCRIPT" ]] || fail 'install-avatar.sh is missing or not executable'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/src"
image="$tmp/src/photo.png"
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Zx2kAAAAASUVORK5CYII=' | base64 -d > "$image"

# A dropped image lands in the configured folder and its installed path is
# printed so the caller can select it.
folder="$tmp/avatars"
out="$("$SCRIPT" "$image" "$folder")"
[[ "$out" == "$folder/photo.png" ]] || fail "unexpected installed path: $out"
[[ -f "$out" ]] || fail 'installed avatar is missing'
cmp -s "$image" "$out" || fail 'installed avatar bytes differ from the source'

# Dropping the same image again must not overwrite the first one.
out2="$("$SCRIPT" "$image" "$folder")"
[[ "$out2" == "$folder/photo-1.png" ]] || fail "duplicate name was not made unique: $out2"
[[ -f "$out2" ]] || fail 'second installed avatar is missing'

# A file:// URL from a drag-drop is accepted as the source.
out3="$("$SCRIPT" "file://$image" "$folder")"
[[ "$out3" == "$folder/photo-2.png" ]] || fail "file URL source was not installed: $out3"
[[ -f "$out3" ]] || fail 'avatar installed from file URL is missing'

# Non-image files and missing sources are rejected without copying anything.
printf 'not an image' > "$tmp/src/note.txt"
if "$SCRIPT" "$tmp/src/note.txt" "$folder" >/dev/null 2>&1; then fail 'non-image file was accepted'; fi
[[ ! -e "$folder/note.txt" ]] || fail 'non-image file was copied into the folder'
if "$SCRIPT" "$tmp/src/missing.png" "$folder" >/dev/null 2>&1; then fail 'missing source was accepted'; fi

# With no folder configured a default avatar folder is created under HOME.
mkdir -p "$tmp/home"
out4="$(HOME="$tmp/home" "$SCRIPT" "$image")"
[[ "$out4" == "$tmp/home/.local/share/end4pc/avatars/photo.png" ]] || fail "unexpected default folder: $out4"
[[ -f "$out4" ]] || fail 'avatar was not installed into the default folder'

echo 'PASS: dropped avatar images are installed into the avatar folder'
