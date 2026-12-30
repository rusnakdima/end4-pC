#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/profile/apply-avatar.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ -x "$SCRIPT" ]] || fail 'apply-avatar.sh is missing or not executable'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
chmod 755 "$tmp"
mkdir -p "$tmp/accounts"
mkdir -p "$tmp/accounts_users"
printf '[User]\nIcon=/stale/old.png\n' > "$tmp/accounts_users/nobody"
image="$tmp/avatar.png"
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Zx2kAAAAASUVORK5CYII=' | base64 -d > "$image"
chmod 644 "$image"

U=nobody
END4PC_AVATAR_HOME="$tmp/home" \
END4PC_AVATAR_FACES_DIR="$tmp/faces" \
END4PC_AVATAR_ACCOUNTS_DIR="$tmp/accounts" \
END4PC_AVATAR_ACCOUNTS_USERS_DIR="$tmp/accounts_users" \
END4PC_AVATAR_USER="$U" SUDO_USER="$U" \
"$SCRIPT" "$image" "$U" >/dev/null

for path in "$tmp/faces/$U.face.icon" "$tmp/home/.face.icon" "$tmp/home/.face" "$tmp/accounts/$U"; do
    [[ -f "$path" ]] || fail "missing avatar output: $path"
done

grep -qxF "Icon=$tmp/accounts/$U" "$tmp/accounts_users/$U" \
    || fail "accounts_users/$U missing Icon=$tmp/accounts/$U"

# Some systems already have a directory at icons/<user>; write inside it
# instead of dropping a randomly named temp file into the directory.
mkdir -p "$tmp/nested_accounts/$U"
END4PC_AVATAR_HOME="$tmp/home" \
END4PC_AVATAR_FACES_DIR="$tmp/faces" \
END4PC_AVATAR_ACCOUNTS_DIR="$tmp/nested_accounts" \
END4PC_AVATAR_ACCOUNTS_USERS_DIR="$tmp/accounts_users" \
END4PC_AVATAR_USER="$U" SUDO_USER="$U" \
"$SCRIPT" "$image" "$U" >/dev/null
[[ -f "$tmp/nested_accounts/$U/$U.face.icon" ]] || fail 'missing avatar in directory-shaped AccountsService path'

grep -qxF "Icon=$tmp/nested_accounts/$U/$U.face.icon" "$tmp/accounts_users/$U" \
    || fail "accounts_users/$U missing Icon=$tmp/nested_accounts/$U/$U.face.icon"

# Refuse to update another account (especially root).
if END4PC_AVATAR_HOME="$tmp/home" END4PC_AVATAR_FACES_DIR="$tmp/faces" \
    SUDO_USER="$U" "$SCRIPT" "$image" root >/dev/null 2>&1; then
    fail 'helper allowed targeting another account (root)'
fi

# Refuse an image the invoking user cannot read.
secret="$tmp/secret.png"
printf 'root-only' > "$secret"
chmod 600 "$secret"
if END4PC_AVATAR_HOME="$tmp/home" END4PC_AVATAR_FACES_DIR="$tmp/faces" \
    SUDO_USER="$U" "$SCRIPT" "$secret" "$U" >/dev/null 2>&1; then
    fail 'helper accepted an image unreadable by the caller'
fi

# Refuse symlink inputs.
ln -s "$image" "$tmp/link.png"
if END4PC_AVATAR_HOME="$tmp/home" END4PC_AVATAR_FACES_DIR="$tmp/faces" \
    SUDO_USER="$U" "$SCRIPT" "$tmp/link.png" "$U" >/dev/null 2>&1; then
    fail 'helper accepted a symlink image'
fi

echo 'PASS: avatar apply writes SDDM, user and AccountsService faces'
