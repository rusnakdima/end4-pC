#!/usr/bin/env bash
# Print the Quickshell instance ID of the shell that loads CONFIG_PATH.
#
# `qs -c end4-pC ipc ...` only finds shells launched by config name. The live
# shell is launched by path (`qs -n -p <config>`), so callers must address it by
# `--id`. The caller supplies the compositor environment (WAYLAND_DISPLAY,
# XDG_RUNTIME_DIR, HYPRLAND_INSTANCE_SIGNATURE).
set -uo pipefail

config_path="${1:?usage: live-shell-id.sh <config.qml path>}"
command -v qs >/dev/null 2>&1 || exit 0

instance=""
listing="$(qs list --all 2>/dev/null)" || exit 0
while IFS= read -r line; do
    if [[ "$line" =~ ^Instance[[:space:]]+([^:]+): ]]; then
        instance="${BASH_REMATCH[1]}"
    elif [[ "$line" == *"Config path:"* && "$line" == *"$config_path"* ]]; then
        printf '%s\n' "$instance"
        exit 0
    fi
done <<< "$listing"
exit 0
