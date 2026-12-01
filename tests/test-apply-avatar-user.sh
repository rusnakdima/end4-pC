#!/usr/bin/env bash
# A selected avatar is published to the user's face files without sudo, so
# the lock screen and any greeter that can read the home directory see it.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/profile/apply-avatar-user.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ -x "$SCRIPT" ]] || fail 'apply-avatar-user.sh is missing or not executable'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
image="$tmp/photo.png"
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Zx2kAAAAASUVORK5CYII=' | base64 -d > "$image"

home="$tmp/home"
HOME="$home" "$SCRIPT" "$image"

for path in "$home/.face.icon" "$home/.face"; do
    [[ -s "$path" ]] || fail "missing or empty face file: $path"
    [[ "$(stat -c '%a' "$path")" == "644" ]] || fail "face file is not world-readable: $path"
done

# Non-image input cannot replace a face file.
printf 'not an image' > "$tmp/note.txt"
if HOME="$home" "$SCRIPT" "$tmp/note.txt" >/dev/null 2>&1; then fail 'non-image file was accepted'; fi

echo 'PASS: user-level avatar apply writes readable face files'
