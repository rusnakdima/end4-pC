#!/usr/bin/env bash
# Apply the avatar chosen in the shell settings to the locations used by SDDM
# and the lock screen. Run as root through the installer's sudoers rule.
set -euo pipefail

caller="${SUDO_USER:-}"
[[ -n "$caller" && "$caller" != "root" ]] || {
    echo "apply-avatar: must be run via sudo by a non-root user" >&2
    exit 2
}
image="${1:?usage: apply-avatar.sh IMAGE USERNAME}"
username="${2:-$caller}"
[[ "$username" == "$caller" ]] || {
    echo "apply-avatar: refusing to update another user's avatar" >&2
    exit 2
}
home="${END4PC_AVATAR_HOME:-$(getent passwd "$username" | cut -d: -f6)}"
faces_dir="${END4PC_AVATAR_FACES_DIR:-/usr/share/sddm/faces}"
accounts_dir="${END4PC_AVATAR_ACCOUNTS_DIR:-/var/lib/AccountsService/icons}"
accounts_users_dir="${END4PC_AVATAR_ACCOUNTS_USERS_DIR:-/var/lib/AccountsService/users}"

[[ -f "$image" && ! -L "$image" ]] || {
    echo "apply-avatar: image is not a regular file: $image" >&2
    exit 1
}
if ! runuser -u "$caller" -- test -r "$image" 2>/dev/null; then
    echo "apply-avatar: image is not readable by $caller" >&2
    exit 1
fi
[[ -n "$home" ]] || home="$HOME"

tmp="$(mktemp /tmp/end4pc-avatar.XXXXXX)"
raw="$(mktemp /tmp/end4pc-avatar-src.XXXXXX)"
trap 'rm -f "$tmp" "$raw"' EXIT
# Snapshot the validated image without following symlinks so later path
# swaps cannot redirect the root copy.
cp --no-dereference -- "$image" "$raw"
[[ -f "$raw" && ! -L "$raw" ]] || {
    echo "apply-avatar: image changed during validation" >&2
    exit 1
}

if command -v magick >/dev/null 2>&1; then
    magick "$raw" -gravity center -extent 1:1 -resize 256x256 "$tmp" 2>/dev/null || cp -f "$raw" "$tmp"
elif command -v convert >/dev/null 2>&1; then
    convert "$raw" -gravity center -extent 1:1 -resize 256x256 "$tmp" 2>/dev/null || cp -f "$raw" "$tmp"
else
    cp -f "$raw" "$tmp"
fi

install -Dm644 "$tmp" "$faces_dir/$username.face.icon"
install -Dm644 "$tmp" "$home/.face.icon"
install -Dm644 "$raw" "$home/.face"

if [[ -d "$accounts_dir" ]]; then
    if [[ -d "$accounts_dir/$username" ]]; then
        icon_target="$accounts_dir/$username/$username.face.icon"
        install -m 644 "$tmp" "$icon_target"
    else
        icon_target="$accounts_dir/$username"
        install -Dm644 "$tmp" "$icon_target"
    fi

    users_file="$accounts_users_dir/$username"
    if [[ -f "$users_file" ]]; then
        if grep -q '^Icon=' "$users_file"; then
            sed -i "s|^Icon=.*|Icon=$icon_target|" "$users_file"
        else
            printf 'Icon=%s\n' "$icon_target" >> "$users_file"
        fi
    fi
fi

if command -v setfacl >/dev/null 2>&1; then
    for greeter in sddm ddm; do
        if id "$greeter" >/dev/null 2>&1; then
            setfacl -m "u:$greeter:x" "$home" 2>/dev/null || true
            setfacl -m "u:$greeter:r" "$home/.face.icon" "$home/.face" 2>/dev/null || true
        fi
    done
fi

echo "apply-avatar: updated avatar for $username"
