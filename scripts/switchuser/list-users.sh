#!/usr/bin/env bash
# List users offered by the lock-screen user picker.
#
# By default this follows SDDM's own rules: MinimumUid, MaximumUid, HideUsers
# and HideShells from /etc/sddm.conf and /etc/sddm.conf.d/*.conf. Pass "true"
# as the first argument to ignore those filters and show every account.
set -euo pipefail

show_all="${1:-false}"

min_uid=1000
max_uid=65534
hide_users=""
hide_shells=""

config_files=(/etc/sddm.conf)
shopt -s nullglob
config_files+=(/etc/sddm.conf.d/*.conf)

for file in "${config_files[@]}"; do
    [[ -r "$file" ]] || continue
    while IFS='=' read -r key value; do
        key="${key//[[:space:]]/}"
        value="${value#"${value%%[![:space:]]*}"}"
        value="${value%"${value##*[![:space:]]}"}"
        case "$key" in
            MinimumUid) min_uid="$value" ;;
            MaximumUid) max_uid="$value" ;;
            HideUsers) hide_users="$value" ;;
            HideShells) hide_shells="$value" ;;
        esac
    done < "$file"
done

getent passwd | awk -F: \
    -v min="$min_uid" -v max="$max_uid" \
    -v hide="$hide_users" -v hide_shells="$hide_shells" \
    -v show_all="$show_all" '
BEGIN {
    n_hide = split(hide, hidden_users, ",")
    n_shells = split(hide_shells, hidden_shells, ",")
    for (i = 1; i <= n_hide; i++) gsub(/^[[:space:]]+|[[:space:]]+$/, "", hidden_users[i])
    for (i = 1; i <= n_shells; i++) gsub(/^[[:space:]]+|[[:space:]]+$/, "", hidden_shells[i])
}
{
    name = $1
    if (name == "" || name == "root") next
    if (show_all != "true") {
        if ($3 < min || $3 >= max) next
        for (i = 1; i <= n_hide; i++) if (name == hidden_users[i]) next
        for (i = 1; i <= n_shells; i++) if ($7 == hidden_shells[i]) next
    }
    print name
}' | sort -u
