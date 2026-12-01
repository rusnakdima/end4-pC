#!/usr/bin/env bash
# Copy an image dropped in Settings (or any avatar popup) into the avatar
# folder, keeping the original filename and never overwriting an existing
# avatar. The installed path is printed on stdout so the caller can select it.
# Runs as the user: the avatar folder is owned by the user, not the system.
set -euo pipefail

usage() { echo "usage: install-avatar.sh IMAGE [FOLDER]" >&2; exit 1; }
fail() { echo "install-avatar: $*" >&2; exit 1; }

source="${1:?$(usage)}"
folder="${2:-}"

# Qt gives drops as file:// URLs; accept a plain path as well.
source="${source#file://}"
[[ -f "$source" ]] || fail "image not found: $source"

case "${source,,}" in
    *.png|*.svg|*.jpg|*.jpeg|*.webp) ;;
    *) fail "unsupported image type: $source" ;;
esac

if [[ -z "$folder" ]]; then
    folder="${END4PC_AVATAR_FOLDER:-${XDG_DATA_HOME:-$HOME/.local/share}/end4pc/avatars}"
fi
# Accept the same ~/ spelling the settings field allows.
[[ "$folder" != "~"* ]] || folder="$HOME${folder#\~}"

mkdir -p -- "$folder" || fail "cannot create avatar folder: $folder"

name="$(basename -- "$source")"
stem="${name%.*}"
ext="${name##*.}"
target="$folder/$name"
n=1
while [[ -e "$target" ]]; do
    target="$folder/$stem-$n.$ext"
    n=$((n + 1))
done

cp -- "$source" "$target" || fail "cannot copy image to: $target"
printf '%s\n' "$target"
