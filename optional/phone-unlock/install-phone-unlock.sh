#!/usr/bin/env bash
set -euo pipefail
readonly prefix=''
service=$prefix/etc/pam.d/end4-phone
template=$(dirname "${BASH_SOURCE[0]}")/end4-phone

fail() { echo "[phone-unlock] $*" >&2; exit 1; }
usage='Usage: install-phone-unlock.sh --install --target-user NAME | --remove'
case ${1:-} in
    --install) [[ $# == 3 && $2 == --target-user && -n $3 ]] || fail "$usage" ;;
    --remove) [[ $# == 1 ]] || fail "$usage" ;;
    -h|--help) echo "$usage"; exit 0 ;;
    *) fail "$usage" ;;
esac
(( EUID == 0 )) || fail 'Run as root.'

matches() {
    [[ -f $1 && ! -L $1 && $(stat -c '%u:%g:%a' -- "$1") == "$2" ]]
}

if [[ -e $service || -L $service ]]; then
    matches "$service" 0:0:644 && cmp -s "$template" "$service" ||
        fail "Refusing to change foreign configuration: $service"
fi
if [[ $1 == --remove ]]; then
    rm -f -- "$service"
    exit 0
fi

uid=$(id -u -- "$3") || fail 'Unknown target user.'
gid=$(id -g -- "$3") || fail 'Unknown target group.'
[[ $uid != 0 && $gid != 0 ]] || fail 'Choose a non-root desktop account and group.'
[[ $(id -gn -- "$3") == "$3" ]] || fail 'Expected a same-name private primary group.'
matches "$prefix/usr/bin/pulseunlock" 0:0:755 &&
    matches "$prefix/usr/lib/security/pam_pulseunlock.so" 0:0:644 &&
    matches "$prefix/usr/local/sbin/pcbu_auth" "0:$gid:4750" ||
    fail 'Missing or unsafe PulseUnlock provider. See optional/phone-unlock/README.md.'

if [[ ! -e $service ]]; then
    # Publish only a complete file and never replace a concurrently created entry.
    stage=$(mktemp -d "${service%/*}/.end4-phone.XXXXXX")
    trap 'rm -f -- "$stage/end4-phone"; rmdir -- "$stage"' EXIT
    install -m 0644 "$template" "$stage/end4-phone"
    ln -T "$stage/end4-phone" "$service"
fi
echo "[phone-unlock] Installed $service"
