#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/profile/apply-avatar.sh"
fail() { echo "FAIL: $*" >&2; exit 1; }
[[ -x "$SCRIPT" ]] || fail 'apply-avatar.sh is missing or not executable'

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/accounts"
mkdir -p "$tmp/accounts_users"
printf '[User]\nIcon=/stale/old.png\n' > "$tmp/accounts_users/tester"
image="$tmp/avatar.png"
printf 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Zx2kAAAAASUVORK5CYII=' | base64 -d > "$image"

END4PC_AVATAR_HOME="$tmp/home" \
END4PC_AVATAR_FACES_DIR="$tmp/faces" \
END4PC_AVATAR_ACCOUNTS_DIR="$tmp/accounts" \
END4PC_AVATAR_ACCOUNTS_USERS_DIR="$tmp/accounts_users" \
END4PC_AVATAR_USER="tester" \
"$SCRIPT" "$image" "tester" >/dev/null

for path in "$tmp/faces/tester.face.icon" "$tmp/home/.face.icon" "$tmp/home/.face" "$tmp/accounts/tester"; do
    [[ -f "$path" ]] || fail "missing avatar output: $path"
done

grep -qxF "Icon=$tmp/accounts/tester" "$tmp/accounts_users/tester" \
    || fail "accounts_users/tester missing Icon=$tmp/accounts/tester"

# Some systems already have a directory at icons/<user>; write inside it
# instead of dropping a randomly named temp file into the directory.
mkdir -p "$tmp/nested_accounts/tester"
END4PC_AVATAR_HOME="$tmp/home" \
END4PC_AVATAR_FACES_DIR="$tmp/faces" \
END4PC_AVATAR_ACCOUNTS_DIR="$tmp/nested_accounts" \
END4PC_AVATAR_ACCOUNTS_USERS_DIR="$tmp/accounts_users" \
END4PC_AVATAR_USER="tester" \
"$SCRIPT" "$image" "tester" >/dev/null
[[ -f "$tmp/nested_accounts/tester/tester.face.icon" ]] || fail 'missing avatar in directory-shaped AccountsService path'

grep -qxF "Icon=$tmp/nested_accounts/tester/tester.face.icon" "$tmp/accounts_users/tester" \
    || fail "accounts_users/tester missing Icon=$tmp/nested_accounts/tester/tester.face.icon"

echo 'PASS: avatar apply writes SDDM, user and AccountsService faces'
