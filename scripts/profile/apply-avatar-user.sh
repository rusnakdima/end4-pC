#!/usr/bin/env bash
# Publish the selected avatar to the user's face files. No root needed:
# SDDM looks in its faces dir first and falls back to ~/.face.icon, and the
# lock screen reads both ~/.face.icon and ~/.face.
set -euo pipefail

fail() { echo "apply-avatar-user: $*" >&2; exit 1; }
image="${1:?usage: apply-avatar-user.sh IMAGE}"
home="${END4PC_AVATAR_HOME:-$HOME}"

[[ -f "$image" ]] || fail "image not found: $image"
case "${image,,}" in
    *.png|*.svg|*.jpg|*.jpeg|*.webp) ;;
    *) fail "unsupported image type: $image" ;;
esac

mkdir -p -- "$home" || fail "cannot create home directory: $home"
tmp="$(mktemp /tmp/end4pc-avatar-user.XXXXXX)"
trap 'rm -f "$tmp"' EXIT

if command -v magick >/dev/null 2>&1; then
    magick "$image" -gravity center -extent 1:1 -resize 256x256 "$tmp" 2>/dev/null || cp -f "$image" "$tmp"
elif command -v convert >/dev/null 2>&1; then
    convert "$image" -gravity center -extent 1:1 -resize 256x256 "$tmp" 2>/dev/null || cp -f "$image" "$tmp"
else
    cp -f "$image" "$tmp"
fi

install -m 644 "$tmp" "$home/.face.icon" || fail "cannot write $home/.face.icon"
install -m 644 "$image" "$home/.face" || fail "cannot write $home/.face"
