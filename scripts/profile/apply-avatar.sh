#!/usr/bin/env bash
# Apply the avatar chosen in the shell settings to the locations used by SDDM
# and the lock screen. Run as root through the installer's sudoers rule.
set -euo pipefail

image="${1:?usage: apply-avatar.sh IMAGE USERNAME}"
username="${2:-${SUDO_USER:-$(id -un)}}"
home="${END4PC_AVATAR_HOME:-$(getent passwd "$username" | cut -d: -f6)}"
faces_dir="${END4PC_AVATAR_FACES_DIR:-/usr/share/sddm/faces}"
accounts_dir="${END4PC_AVATAR_ACCOUNTS_DIR:-/var/lib/AccountsService/icons}"
accounts_users_dir="${END4PC_AVATAR_ACCOUNTS_USERS_DIR:-/var/lib/AccountsService/users}"

[[ -f "$image" ]] || { echo "apply-avatar: image not found: $image" >&2; exit 1; }
[[ -n "$home" ]] || home="$HOME"

tmp="$(mktemp /tmp/end4pc-avatar.XXXXXX)"
trap 'rm -f "$tmp"' EXIT

if command -v magick >/dev/null 2>&1; then
    magick "$image" -gravity center -extent 1:1 -resize 256x256 "$tmp" 2>/dev/null || cp -f "$image" "$tmp"
elif command -v convert >/dev/null 2>&1; then
    convert "$image" -gravity center -extent 1:1 -resize 256x256 "$tmp" 2>/dev/null || cp -f "$image" "$tmp"
else
    cp -f "$image" "$tmp"
fi

install -Dm644 "$tmp" "$faces_dir/$username.face.icon"
install -Dm644 "$tmp" "$home/.face.icon"
install -Dm644 "$image" "$home/.face"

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
