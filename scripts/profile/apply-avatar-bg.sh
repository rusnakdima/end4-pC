#!/usr/bin/env bash
# Apply the selected avatar in a detached, low-priority job.
#
# Choosing an avatar must never block the shell's QML event loop: image
# conversion and the root helper run here, outside QuickShell, with their
# output redirected to a state log. The first invocation re-execs itself via
# setsid so the job is fully independent of the caller.
set -uo pipefail

image="${1:?usage: apply-avatar-bg.sh IMAGE [USERNAME]}"
username="${2:-${SUDO_USER:-$(id -un)}}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
log="${XDG_STATE_HOME:-$HOME/.local/state}/end4pc/avatar-apply.log"

if [[ -z "${END4PC_AVATAR_BG_CHILD:-}" ]]; then
    mkdir -p -- "$(dirname -- "$log")"
    export END4PC_AVATAR_BG_CHILD=1
    setsid nohup "$0" "$image" "$username" </dev/null >>"$log" 2>&1 &
    exit 0
fi

run_step() {
    printf '[%s] avatar apply: %s\n' "$(date -Is)" "$*" >>"$log" 2>&1
    nice -n 10 ionice -c3 "$@" >>"$log" 2>&1 || true
}

run_step bash "$script_dir/apply-avatar-user.sh" "$image"
run_step sudo -n /usr/local/bin/end4pc-apply-avatar "$image" "$username"
