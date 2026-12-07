#!/usr/bin/env bash
# Run a GUI application with a live session environment.
#
# Quickshell can inherit an empty DISPLAY and no XAUTHORITY from the user
# manager (the session env refresh runs after the shell starts). Wayland-native
# apps are unaffected, but X11/Electron apps -- YouTube Music, Antigravity,
# Outlook, ... -- exit immediately with "Missing X server or $DISPLAY" when
# launched from the global search. gui-env.sh resolves the live XWayland
# socket and auth file, so source it before exec'ing the requested command.
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=gui-env.sh
. "$script_dir/gui-env.sh"

# Put the app in its own systemd user unit instead of the shell's cgroup.
# Quickshell's execDetached() creates a new session but not a new cgroup, so a
# shell/theme restart killed every launcher-opened app along with the shell.
# A transient unit is independent of the shell and is collected on app exit.
if command -v systemd-run >/dev/null 2>&1 &&
   [[ -n "${XDG_RUNTIME_DIR:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
    if systemd-run --user --collect "$@"; then
        exit 0
    fi
fi

# Fallback for systems without an accessible user manager.
exec "$@"
