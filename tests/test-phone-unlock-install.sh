#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d "$PWD/tests/.phone-install-XXXXXX")
trap 'rm -rf "$dir"' EXIT
bash install.sh --help | grep -F -- '--with-phone-unlock' || { echo 'FAIL: missing opt-in'; exit 1; }
sed '/^while ((\$#)); do/,$!b; /^done$/q' install.sh > "$dir/parse"
echo 'echo "$WITH_PHONE_UNLOCK"' >> "$dir/parse"
[[ $(bash "$dir/parse") == 0 && $(bash "$dir/parse" --with-phone-unlock) == 1 ]]
# Rewrite a disposable copy rather than support root path overrides in production.
script=$dir/install-phone-unlock.sh
sed -e 's/^readonly prefix=.*/readonly prefix="$FIXTURE"/' -e 's/(( EUID == 0 ))/true/' optional/phone-unlock/install-phone-unlock.sh > "$script"
grep -Fxq 'readonly prefix="$FIXTURE"' "$script"
export FIXTURE=$dir
mkdir -p "$dir"/{etc/pam.d,usr/{lib/security,local/sbin,bin}}
service=$dir/etc/pam.d/end4-phone
module=$dir/usr/lib/security/pam_pulseunlock.so
helper=$dir/usr/local/sbin/pcbu_auth
cli=$dir/usr/bin/pulseunlock
cp optional/phone-unlock/end4-phone "$dir/"
# Simulate privileged metadata without creating a privileged executable.
cat > "$dir/id" <<'ID'
#!/bin/bash
case $1 in -gn) echo "${GROUP_NAME:-alice}";; *) echo 1000;; esac
ID
cat > "$dir/stat" <<'STAT'
#!/bin/bash
file=${!#}
case "$file" in
    */pcbu_auth) echo "${HELPER_META:-0:1000:4750}";;
    *) echo "0:0:$(/usr/bin/stat -c %a "$file")";;
esac
STAT
chmod +x "$dir/id" "$dir/stat"
export PATH="$dir:$PATH"
run() { bash "$script" "$@"; }
add() { run --install --target-user alice; }
reject() { if "$@" 2>"$dir/error"; then echo "FAIL: unexpectedly accepted $*"; exit 1; fi; }
reject add
touch "$module" "$cli" "$helper"
chmod 644 "$module"
chmod 755 "$cli"
for HELPER_META in 0:1000:4755 0:2000:4750 1000:1000:4750 0:1000:750; do
    export HELPER_META
    reject add
done
unset HELPER_META
GROUP_NAME=users reject add
chmod 666 "$module"
reject add
chmod 644 "$module"
[[ ! -e $service ]]
add
add
cmp "$service" "$dir/end4-phone"
[[ $(stat -c %a "$service") == 0:0:644 ]]
rm "$helper"
run --remove
run --remove
[[ ! -e $service ]]
touch "$helper"
echo foreign > "$service"
reject add
reject run --remove
[[ $(cat "$service") == foreign ]]
rm "$service"
ln -s "$dir/end4-phone" "$service"
reject add
reject run --remove
[[ -L $service ]]
echo 'PASS: opt-in, provider checks, install/remove and foreign file protection'
