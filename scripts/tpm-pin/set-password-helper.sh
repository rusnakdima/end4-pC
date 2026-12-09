#!/usr/bin/env bash
# Root helper: set the calling user's account password.
# The new password arrives in the environment and is never logged or placed on
# a command line. The GUI verifies the current password via PAM before calling.
set -euo pipefail

user="${1:-}"
new="${END4PC_NEW_PASSWORD:-}"
[[ -n "$user" && -n "$new" ]] || exit 2
[[ -n "$(getent passwd "$user")" ]] || exit 2

printf '%s:%s\n' "$user" "$new" | chpasswd
unset new
echo "Password updated for $user"
