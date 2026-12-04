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
#   save [name]     snapshot the current session (unnamed = "last")
#   restore [name]  restore a snapshot (unnamed = "last")
#   delete <name>   remove a snapshot
#   set-restore on|off   toggle restore_on_start in the TOML config
#   prepare-exit on|off  set the flag, then save when enabled
#
# Overrides (used by the tests and by alternate hypr-persist configs):
#   HYPERSIST_BIN          path/name of the hypr-persist binary
#   HYPERSIST_SESSION_DIR  directory holding the .toml session files
#   HYPERSIST_CONFIG       path to hypr-persist.toml
#
set -uo pipefail

BIN="${HYPERSIST_BIN:-hypr-persist}"
SESSION_DIR="${HYPERSIST_SESSION_DIR:-${HOME:-/tmp}/.local/share/hypr-persist/sessions}"
CONFIG="${HYPERSIST_CONFIG:-${HOME:-/tmp}/.config/hypr/hypr-persist.toml}"

emit() { printf '%s\n' "$1"; }

# Upstream defaults restore_on_start to true, so a missing key or config file
# means "reopen windows" rather than "start empty".
restore_flag() {
    python3 - "$CONFIG" <<'PY'
import pathlib, re, sys
text = ""
try:
    text = pathlib.Path(sys.argv[1]).read_text()
except OSError:
    pass
in_general = False
for line in text.splitlines():
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        in_general = stripped == "[general]"
    elif in_general:
        match = re.match(r"^restore_on_start\s*=\s*([^#]+)", stripped)
        if match:
            value = match.group(1).strip().lower()
            print("true" if value in ("true", "1", "yes") else "false")
            break
else:
    print("true")
PY
}

write_restore_flag() {
    local value="$1"
    python3 - "$CONFIG" "$value" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
enabled = sys.argv[2] == "true"
entry = "restore_on_start = " + ("true" if enabled else "false")
try:
    text = path.read_text()
except OSError:
    text = ""
lines = text.splitlines()
in_general = False
for i, line in enumerate(lines):
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        in_general = stripped == "[general]"
    elif in_general and re.match(r"^restore_on_start\s*=", stripped):
        lines[i] = entry
        break
else:
    for i, line in enumerate(lines):
        if line.strip() == "[general]":
            lines.insert(i + 1, entry)
            break
    else:
        lines = ["[general]", entry] + lines
path.parent.mkdir(parents=True, exist_ok=True)
path.write_text("\n".join(lines) + "\n")
PY
}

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
        flag=$(restore_flag)
        if command -v "$BIN" >/dev/null 2>&1; then
            emit "$(jq -nc --arg binary "$BIN" --arg flag "$flag" \
                '{ok: true, available: true, binary: $binary, restoreOnStart: ($flag == "true")}')"
        else
            emit "$(jq -nc --arg binary "$BIN" --arg flag "$flag" \
                '{ok: true, available: false, binary: $binary, restoreOnStart: ($flag == "true"),
                  error: "hypr-persist is not installed"}')"
        fi
        ;;

    set-restore)
        case "${2:-}" in
            on)  flag=true ;;
            off) flag=false ;;
            *)
                emit '{"ok": false, "error": "set-restore needs on or off"}'
                exit 2
                ;;
        esac
        if ! write_restore_flag "$flag"; then
            emit "$(jq -nc --arg flag "$flag" \
                '{ok: false, action: "set-restore", restoreOnStart: ($flag == "true"),
                  error: "could not write hypr-persist config"}')"
            exit 1
        fi
        emit "$(jq -nc --arg flag "$flag" \
            '{ok: true, action: "set-restore", restoreOnStart: ($flag == "true")}')"
        ;;

    prepare-exit)
        case "${2:-}" in
            on)  flag=true ;;
            off) flag=false ;;
            *)
                emit '{"ok": false, "error": "prepare-exit needs on or off"}'
                exit 2
                ;;
        esac
        if ! write_restore_flag "$flag"; then
            emit "$(jq -nc --arg flag "$flag" \
                '{ok: false, action: "prepare-exit", restoreOnStart: ($flag == "true"),
                  saved: false, error: "could not write hypr-persist config"}')"
            exit 1
        fi
        saved=false
        error=""
        if [[ $flag == true ]]; then
            if command -v "$BIN" >/dev/null 2>&1; then
                if "$BIN" save >/dev/null 2>&1; then
                    saved=true
                else
                    error="hypr-persist save failed"
                fi
            else
                error="hypr-persist is not installed: $BIN"
            fi
        fi
        emit "$(jq -nc --arg flag "$flag" --argjson saved "$saved" --arg error "$error" \
            '{ok: true, action: "prepare-exit", restoreOnStart: ($flag == "true"), saved: $saved}
             + (if $error == "" then {} else {error: $error} end)')"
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
        emit '{"ok": false, "error": "usage: sessionctl.sh list|status|save [name]|restore [name]|delete <name>|set-restore on|off|prepare-exit on|off"}'
        exit 2
        ;;
esac
