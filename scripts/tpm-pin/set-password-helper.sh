#!/bin/bash -p
# Root helper: set the calling user's account password.
# The new password arrives as the first line on stdin, never on the command
# line or in the environment. One line only; control characters are rejected,
# so a newline cannot inject an extra user:password record into chpasswd.
# The sudoers rule is NOPASSWD only (no SETENV): sudo resets the environment.
set -euo pipefail
umask 077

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

new=""
IFS= read -r new || exit 2
if IFS= read -r _extra; then
    echo "end4pc-set-password: unexpected extra input" >&2
    exit 2
fi
[[ -n "$new" ]] || exit 2
if [[ "$new" == *[[:cntrl:]]* ]]; then
    echo "end4pc-set-password: password must not contain control characters" >&2
    exit 2
fi
[[ -n "$(getent passwd "$user")" ]] || exit 2

printf '%s:%s\n' "$user" "$new" | chpasswd
unset new
echo "Password updated for $user"
