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
HYPRCTL="${HYPRCTL_BIN:-hyprctl}"
WORKSPACES_FILE="${HYPRLAND_WORKSPACES_FILE:-${HOME:-/tmp}/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua}"
LAYOUT_PY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/layout.py"

emit() { printf '%s\n' "$1"; }

# Regenerate the workspace→monitor bindings from the snapshot just written.
# A missing hyprctl (offline tests, no compositor) is not an error; a failed
# write of the generated file is.
write_workspace_rules() {
    local session="$1" monitors
    monitors=$("$HYPRCTL" -j monitors 2>/dev/null) || monitors=""
    [[ -n "$monitors" ]] || return 0
    python3 "$LAYOUT_PY" write --session "$session" \
        --monitors-json "$monitors" --file "$WORKSPACES_FILE" >/dev/null 2>&1
}

# After upstream restore: put saved workspaces back on their saved monitors
# (now that windows exist) and relaunch any window that did not come up.
reconcile_restore() {
    local session="$1" monitors clients prior pair ws mon missing
    monitors=$("$HYPRCTL" -j monitors 2>/dev/null) || return 0
    [[ -n "$monitors" ]] || return 0
    clients=$("$HYPRCTL" -j clients 2>/dev/null) || return 0

    prior=$("$HYPRCTL" -j getoption misc:focus_on_activate 2>/dev/null \
        | python3 -c 'import json,sys
try: print("true" if json.load(sys.stdin).get("bool") else "false")
except Exception: print("true")' 2>/dev/null)
    [[ -n "$prior" ]] || prior=true
    "$HYPRCTL" keyword misc:focus_on_activate false >/dev/null 2>&1 || true

    while IFS=$'\t' read -r ws mon; do
        [[ -n "$ws" && -n "$mon" ]] || continue
        "$HYPRCTL" dispatch moveworkspacetomonitor "$ws" "$mon" >/dev/null 2>&1 || true
    done < <(python3 - "$session" "$monitors" <<'PY'
import json, sys, tomllib
session, monitors_json = sys.argv[1], sys.argv[2]
with open(session, "rb") as fh:
    windows = tomllib.load(fh).get("window", [])
connected = {m.get("name", "") for m in json.loads(monitors_json)}
seen = set()
for w in windows:
    pair = (str(w.get("workspace", "")), str(w.get("monitor", "")))
    if all(pair) and pair[1] in connected and pair not in seen:
        seen.add(pair)
        print("%s\t%s" % pair)
PY
    )

    missing=$(python3 "$LAYOUT_PY" missing --session "$session" \
        --clients-json "$clients" 2>/dev/null) || missing="[]"
    while IFS=$'\t' read -r ws cmd; do
        [[ -n "$ws" && -n "$cmd" ]] || continue
        "$HYPRCTL" dispatch exec "[workspace $ws silent] $cmd" >/dev/null 2>&1 || true
    done < <(printf '%s' "$missing" | python3 -c 'import json,sys
try:
    for w in json.load(sys.stdin):
        print(str(w.get("workspace","")) + "\t" + str(w.get("launch_cmd","")))
except Exception:
    pass' 2>/dev/null)

    "$HYPRCTL" keyword misc:focus_on_activate "$prior" >/dev/null 2>&1 || true
}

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
                    if ! write_workspace_rules "$SESSION_DIR/last.toml"; then
                        error="could not write workspace rules"
                    fi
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
        if [[ "$action" == restore ]]; then
            reconcile_restore "$SESSION_DIR/${name:-last}.toml"
        else
            write_workspace_rules "$SESSION_DIR/${name:-last}.toml" || true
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

    reconcile)
        # Called once from the Hyprland start handler after the daemon has
        # restored. Do not call hypr-persist restore again.
        reconcile_restore "$SESSION_DIR/last.toml"
        emit '{"ok": true, "action": "reconcile"}'
        ;;

    *)
        emit '{"ok": false, "error": "usage: sessionctl.sh list|status|save [name]|restore [name]|delete <name>|set-restore on|off|prepare-exit on|off|reconcile"}'
        exit 2
        ;;
esac
