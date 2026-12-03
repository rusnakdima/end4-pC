#!/usr/bin/env bash
#
# sessionctl.sh — JSON bridge between the end4-pC shell and hypr-persist.
#
# The QML service (services/SessionRestore.qml) calls this helper through a
# Quickshell Process and parses one JSON object from stdout. Keeping the
# command/JSON translation in a script makes it testable without a Wayland
# session, a running Hyprland or an AUR install.
#
# Commands:
#   list            saved sessions, newest name order hidden (sorted by name)
#   status          tool availability
#   save [name]     snapshot the current session
#   restore [name]  restore a snapshot (or the pinned/latest one)
#   delete <name>   remove a snapshot
#
# Overrides (used by the tests and by alternate hypr-persist configs):
#   HYPERSIST_BIN          path/name of the hypr-persist binary
#   HYPERSIST_SESSION_DIR  directory holding the .toml session files
#
set -uo pipefail

BIN="${HYPERSIST_BIN:-hypr-persist}"
SESSION_DIR="${HYPERSIST_SESSION_DIR:-${HOME:-/tmp}/.local/share/hypr-persist/sessions}"

emit() { printf '%s\n' "$1"; }

require_binary() {
    if ! command -v "$BIN" >/dev/null 2>&1; then
        emit "$(jq -nc --arg binary "$BIN" \
            '{ok: false, error: ("hypr-persist is not installed: " + $binary)}')"
        exit 1
    fi
}

case "${1:-}" in
    list)
        sessions=$(find "$SESSION_DIR" -maxdepth 1 -type f -name '*.toml' -printf '%f\n' 2>/dev/null \
            | sed 's/\.toml$//' | sort \
            | jq -R -s --arg dir "$SESSION_DIR" \
                'split("\n") | map(select(length > 0)) | map({name: ., path: ($dir + "/" + . + ".toml")})')
        emit "$(jq -nc --argjson sessions "$sessions" '{ok: true, sessions: $sessions}')"
        ;;

    status)
        if command -v "$BIN" >/dev/null 2>&1; then
            emit "$(jq -nc --arg binary "$BIN" '{ok: true, available: true, binary: $binary}')"
        else
            emit "$(jq -nc --arg binary "$BIN" \
                '{ok: true, available: false, binary: $binary, error: "hypr-persist is not installed"}')"
        fi
        ;;

    save|restore)
        action="$1"
        name="${2:-}"
        require_binary
        if [[ -n "$name" ]]; then
            "$BIN" "$action" "$name" >/dev/null 2>&1
        else
            "$BIN" "$action" >/dev/null 2>&1
        fi
        if [[ $? -ne 0 ]]; then
            emit "$(jq -nc --arg action "$action" \
                '{ok: false, action: $action, error: "hypr-persist action failed"}')"
            exit 1
        fi
        emit "$(jq -nc --arg action "$action" --arg name "$name" \
            '{ok: true, action: $action, name: $name}')"
        ;;

    delete)
        name="${2:-}"
        if [[ -z "$name" ]]; then
            emit '{"ok": false, "error": "delete needs a session name"}'
            exit 2
        fi
        require_binary
        "$BIN" delete "$name" >/dev/null 2>&1
        if [[ $? -ne 0 ]]; then
            emit "$(jq -nc --arg name "$name" \
                '{ok: false, action: "delete", name: $name, error: "hypr-persist action failed"}')"
            exit 1
        fi
        emit "$(jq -nc --arg name "$name" '{ok: true, action: "delete", name: $name}')"
        ;;

    *)
        emit '{"ok": false, "error": "usage: sessionctl.sh list|status|save [name]|restore [name]|delete <name>"}'
        exit 2
        ;;
esac
