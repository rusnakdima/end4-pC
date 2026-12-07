#!/usr/bin/env bash
# Start Quickshell with a live GUI environment.
#
# execs.lua starts the shell before sync-session-env.sh refreshes the systemd
# user manager, so the shell can inherit an empty DISPLAY and no XAUTHORITY.
# Sourcing gui-env.sh first fixes that for every process the shell later
# launches: global search, dock, taskbar, start menu app grid, ... .
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=gui-env.sh
. "$script_dir/gui-env.sh"
exec qs "$@"
