#!/usr/bin/env bash
# Root helper: set the calling user's account password.
# The new password arrives in the environment and is never logged or placed on
# a command line. The GUI verifies the current password via PAM before calling.
set -euo pipefail

caller="${SUDO_USER:-}"
[[ -n "$caller" && "$caller" != "root" ]] || {
    echo "end4pc-set-password: must be run via sudo by a non-root user" >&2
    exit 2
}
user="${1:-$caller}"
[[ "$user" == "$caller" ]] || {
    echo "end4pc-set-password: refusing to change another user's password" >&2
    exit 2
}
new="${END4PC_NEW_PASSWORD:-}"
[[ -n "$new" ]] || exit 2
[[ -n "$(getent passwd "$user")" ]] || exit 2

printf '%s:%s\n' "$user" "$new" | chpasswd
unset new
echo "Password updated for $user"
