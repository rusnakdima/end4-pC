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
#   snapshot-terminal   rewrite the periodic excluded-apps (kitty, zen) sidecar
#   inhibit-start/stop   take/release the idle inhibitor held during restore
#   start-daemon        stop stale hypr-persist daemons, then exec a fresh one
#
# Overrides (used by the tests and by alternate hypr-persist configs):
#   HYPERSIST_BIN          path/name of the hypr-persist binary
#   HYPERSIST_SESSION_DIR  directory holding the .toml session files
#   HYPERSIST_CONFIG       path to hypr-persist.toml
#   END4PC_LOCK_MARKER     lock-state marker file (default: runtime dir)
#   END4PC_LOCKED          force locked (1) / unlocked (0) detection, tests
#   END4PC_PROC_ROOT       process table scanned before relaunching (default /proc)
#   END4PC_RESTORE_MARKER  restore-in-progress marker (default: runtime dir)
#   SESSIONCTL_RESTORE_MARKER_MAX_AGE  seconds before a marker is stale, tests
#   SESSIONCTL_LOCK_WAIT_SEC / SESSIONCTL_RECONCILE_PASSES / delays, tests
#   SYSTEMCTL_BIN / SYSTEMD_RUN_BIN / PKILL_BIN  inhibitor and daemon plumbing, tests
#
set -uo pipefail

BIN="${HYPERSIST_BIN:-hypr-persist}"
SESSION_DIR="${HYPERSIST_SESSION_DIR:-${HOME:-/tmp}/.local/share/hypr-persist/sessions}"
CONFIG="${HYPERSIST_CONFIG:-${HOME:-/tmp}/.config/hypr/hypr-persist.toml}"
HYPRCTL="${HYPRCTL_BIN:-hyprctl}"
WORKSPACES_FILE="${HYPRLAND_WORKSPACES_FILE:-${HOME:-/tmp}/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua}"
LAYOUT_PY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/layout.py"
# Periodic snapshot of the daemon-excluded apps (kitty, zen), outside
# SESSION_DIR so `list` never shows it as a named session. Written by the
# shell service every minute; merged into reconcile for the unnamed "last"
# session only, so shutdown paths that skip prepare-exit still restore
# them (60 s stale, like the daemon's own autosaves).
TERMINAL_SIDECAR="${END4PC_TERMINAL_SIDECAR:-$(dirname "$SESSION_DIR")/end4pc-terminal.toml}"

emit() { printf '%s\n' "$1"; }

# JSON string literal == Lua double-quoted string for the values we embed
# (workspace/monitor names, launch commands): both escape " and \ alike.
lua_quote() {
    python3 -c 'import json,sys; print(json.dumps(sys.argv[1], ensure_ascii=False))' "$1"
}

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

# kitty and zen are excluded in hypr-persist.toml (the daemon would reopen
# a maximized terminal over every app, and launch the single-instance
# browser once per saved window), so record their placement ourselves,
# always tiled. Missing hyprctl (offline tests) is not an error.
inject_excluded() {
    local session="$1" clients monitors
    clients=$("$HYPRCTL" -j clients 2>/dev/null) || return 0
    [[ -n "$clients" ]] || return 0
    monitors=$("$HYPRCTL" -j monitors 2>/dev/null) || monitors=""
    python3 "$LAYOUT_PY" inject-terminal --session "$session" \
        --clients-json "$clients" --monitors-json "$monitors" >/dev/null 2>&1 || true
}

current_clients() {
    "$HYPRCTL" -j clients 2>/dev/null || printf '[]'
}

current_monitors() {
    "$HYPRCTL" -j monitors 2>/dev/null || printf '[]'
}

snapshot_excluded_sidecar() {
    local windows
    windows=$(python3 "$LAYOUT_PY" snapshot-terminal --file "$TERMINAL_SIDECAR" \
        --clients-json "$(current_clients)" \
        --monitors-json "$(current_monitors)" 2>/dev/null) || windows=0
    case "$windows" in
        ''|*[!0-9]*) windows=0 ;;
    esac
    printf '%s' "$windows"
}

# --- lock awareness ---------------------------------------------------------
# Placement dispatches issued while the session is locked do not stick, and
# the failure is invisible behind the lock screen. Restores therefore wait
# (bounded) for unlock before reconciling, and retry over a few passes for
# slow-starting apps. The QML service additionally defers a manual restore
# requested while locked until unlock; this layer covers the login path
# (the hypr-persist daemon has already restored by then) and direct CLI use.
#
# Locked state comes from the shell's own marker ($XDG_RUNTIME_DIR/
# end4-pC-locked, holding the Hyprland instance signature; a blank marker
# means unlocked — see GlobalStates.qml), with END4PC_LOCKED as a test
# override. During a restore we also hold a logind idle inhibitor through a
# transient systemd unit: best-effort protection against an idle lock firing
# mid-restore (e.g. a 5 s idle timeout straight after login, before any
# input). It never touches the lock screen itself, and RuntimeMaxSec bounds
# a leaked holder.
LOCK_MARKER_FILE="${END4PC_LOCK_MARKER:-${XDG_RUNTIME_DIR:-/tmp}/end4-pC-locked}"
# Present from the Hyprland start handler until reconcile finishes. The
# shell's periodic excluded-apps snapshot must not run while it exists:
# right after login it would overwrite the saved sidecar with the (still
# mostly empty) live client list before reconcile can relaunch missing apps.
RESTORE_MARKER="${END4PC_RESTORE_MARKER:-${XDG_RUNTIME_DIR:-/tmp}/end4pc-session-restore-active}"
RESTORE_MARKER_MAX_AGE="${SESSIONCTL_RESTORE_MARKER_MAX_AGE:-600}"
LOCK_WAIT_SEC="${SESSIONCTL_LOCK_WAIT_SEC:-120}"
LOCK_POLL_SEC="${SESSIONCTL_LOCK_POLL_SEC:-2}"
RECONCILE_PASSES="${SESSIONCTL_RECONCILE_PASSES:-3}"
RECONCILE_DELAY_SEC="${SESSIONCTL_RECONCILE_DELAY_SEC:-5}"
SYSTEMCTL_BIN="${SYSTEMCTL_BIN:-systemctl}"
SYSTEMD_RUN_BIN="${SYSTEMD_RUN_BIN:-systemd-run}"
PKILL_BIN="${PKILL_BIN:-pkill}"
INHIBIT_UNIT="${SESSIONCTL_INHIBIT_UNIT:-end4pc-restore-inhibit}"
INHIBIT_MAXSEC="${SESSIONCTL_INHIBIT_MAXSEC:-900}"

INHIBIT_HELD=0
FOCUS_PRIOR=""
FOCUS_RESTORE_PENDING=0
RESTORE_MARK_HELD=0
# Workspace the user was on when a restore started; the EXIT trap returns
# there so a restore never leaves the session on some other workspace.
RESTORE_START_WS=""

mark_restore_started() {
    : > "$RESTORE_MARKER" 2>/dev/null || true
    RESTORE_MARK_HELD=1
}

mark_restore_done() {
    rm -f "$RESTORE_MARKER" 2>/dev/null || true
    RESTORE_MARK_HELD=0
}

restore_in_progress() {
    [[ -f "$RESTORE_MARKER" ]] || return 1
    local mtime now
    mtime=$(stat -c %Y "$RESTORE_MARKER" 2>/dev/null) || mtime=0
    now=$(date +%s)
    if (( mtime > 0 && now - mtime > RESTORE_MARKER_MAX_AGE )); then
        rm -f "$RESTORE_MARKER" 2>/dev/null || true
        return 1
    fi
    return 0
}

inhibit_stop() {
    [[ -n "${SESSIONCTL_NO_INHIBIT:-}" ]] && return 0
    command -v "$SYSTEMCTL_BIN" >/dev/null 2>&1 || return 0
    "$SYSTEMCTL_BIN" --user stop "$INHIBIT_UNIT.service" >/dev/null 2>&1 || true
}

inhibit_start() {
    [[ -n "${SESSIONCTL_NO_INHIBIT:-}" ]] && return 0
    command -v "$SYSTEMD_RUN_BIN" >/dev/null 2>&1 || return 0
    # A duplicate start (unit already held from the login block) fails and is
    # ignored; INHIBIT_HELD still marks this process as responsible for the
    # final stop, bounded by RuntimeMaxSec either way.
    "$SYSTEMD_RUN_BIN" --user --collect --unit="$INHIBIT_UNIT" \
        -p "RuntimeMaxSec=${INHIBIT_MAXSEC}s" \
        systemd-inhibit --what=idle --who=end4-pC --why="Session restore" \
        --mode=block sleep "$INHIBIT_MAXSEC" >/dev/null 2>&1 || true
    INHIBIT_HELD=1
}

# Hyprland 0.57 (Lua config): `hyprctl keyword` is a no-op ("unknown
# request"), the working form is hl.config via eval. Fall back to keyword
# for older compositors that still honour it.
set_focus_on_activate() {
    local value="$1"
    if "$HYPRCTL" eval "hl.config({ misc = { focus_on_activate = $value } })" >/dev/null 2>&1; then
        return 0
    fi
    "$HYPRCTL" keyword misc:focus_on_activate "$value" >/dev/null 2>&1 || true
}

active_workspace_name() {
    "$HYPRCTL" -j activeworkspace 2>/dev/null | python3 -c 'import json,sys
try: print(json.load(sys.stdin).get("name",""))
except Exception: pass' 2>/dev/null
}

capture_start_workspace() {
    [[ -n "$RESTORE_START_WS" ]] || RESTORE_START_WS="$(active_workspace_name)"
}

# Single EXIT trap: return to the starting workspace, hand
# focus_on_activate back and release the idle inhibitor, even when a pass
# fails halfway.
cleanup_restore() {
    if [[ -n "${RESTORE_START_WS:-}" ]]; then
        local now_ws
        now_ws="$(active_workspace_name)"
        if [[ -n "$now_ws" && "$now_ws" != "$RESTORE_START_WS" ]]; then
            "$HYPRCTL" dispatch "hl.dsp.focus({ workspace = $(lua_quote "$RESTORE_START_WS") })" >/dev/null 2>&1 || true
        fi
    fi
    if [[ $FOCUS_RESTORE_PENDING == 1 && -n "$FOCUS_PRIOR" ]]; then
        set_focus_on_activate "$FOCUS_PRIOR"
        FOCUS_RESTORE_PENDING=0
    fi
    if [[ $INHIBIT_HELD == 1 ]]; then
        inhibit_stop
        INHIBIT_HELD=0
    fi
    if [[ $RESTORE_MARK_HELD == 1 ]]; then
        mark_restore_done
    fi
}
trap cleanup_restore EXIT

is_locked() {
    case "${END4PC_LOCKED:-}" in
        1|true|yes) return 0 ;;
        0|false|no) return 1 ;;
    esac
    local marker sig
    marker=$(tr -d '[:space:]' < "$LOCK_MARKER_FILE" 2>/dev/null) || marker=""
    [[ -n "$marker" ]] || return 1
    sig="${HYPRLAND_INSTANCE_SIGNATURE:-}"
    [[ -z "$sig" || "$marker" == "$sig" ]]
}

wait_until_unlocked() {
    local max_polls poll=0
    max_polls=$(awk -v w="$LOCK_WAIT_SEC" -v p="$LOCK_POLL_SEC" \
        'BEGIN { if (p <= 0) p = 1; n = int(w / p); print (n < 1 ? 1 : n) }' \
        2>/dev/null) || max_polls=60
    [[ "$max_polls" =~ ^[0-9]+$ ]] || max_polls=60
    while is_locked; do
        if (( poll >= max_polls )); then return 1; fi
        sleep "$LOCK_POLL_SEC" 2>/dev/null || sleep 1
        poll=$((poll + 1))
    done
    return 0
}

# After upstream restore: put saved workspaces back on their saved monitors
# (now that windows exist) and relaunch any window that did not come up.
# Waits for unlock first, then makes up to RECONCILE_PASSES passes, each
# relaunched window only once per invocation so slow apps are not duplicated.
reconcile_restore() {
    local session="$1" monitors clients prior ws mon missing pass relaunched_this key app cmd
    local moves maddr mws
    inhibit_start
    capture_start_workspace
    wait_until_unlocked || true

    monitors=$("$HYPRCTL" -j monitors 2>/dev/null) || return 0
    [[ -n "$monitors" ]] || return 0

    prior=$("$HYPRCTL" -j getoption misc:focus_on_activate 2>/dev/null \
        | python3 -c 'import json,sys
try: print("true" if json.load(sys.stdin).get("bool") else "false")
except Exception: print("true")' 2>/dev/null)
    [[ -n "$prior" ]] || prior=true
    FOCUS_PRIOR="$prior"
    FOCUS_RESTORE_PENDING=1
    set_focus_on_activate false

    local -A relaunched=()
    local -A launched_single=()
    for ((pass = 1; pass <= RECONCILE_PASSES; pass++)); do
        clients=$("$HYPRCTL" -j clients 2>/dev/null) || clients="[]"
        [[ -n "$clients" ]] || clients="[]"

        while IFS=$'\t' read -r ws mon; do
            [[ -n "$ws" && -n "$mon" ]] || continue
            # Lua dispatcher form: the legacy `dispatch moveworkspacetomonitor`
            # spelling is parsed as Lua by current Hyprland and always errors.
            "$HYPRCTL" dispatch "hl.dsp.workspace.move({ workspace = $(lua_quote "$ws"), monitor = $(lua_quote "$mon") })" >/dev/null 2>&1 || true
        done < <(python3 - "$session" "$monitors" 2>/dev/null <<'PY'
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

        # Windows that came up on the wrong workspace are moved silently
        # (follow = false), never relaunched. This matters for
        # single-instance browsers: a remote launch ignores the silent
        # exec rule below and lands on the running instance's workspace.
        misplaced_args=(misplaced --session "$session" --clients-json "$clients")
        if [[ "$session" == "$SESSION_DIR/last.toml" && -f "$TERMINAL_SIDECAR" ]]; then
            misplaced_args+=(--extra-session "$TERMINAL_SIDECAR")
        fi
        moves=$(python3 "$LAYOUT_PY" "${misplaced_args[@]}" 2>/dev/null) || moves="[]"
        while IFS=$'\t' read -r app maddr mws; do
            [[ -n "$maddr" && -n "$mws" ]] || continue
            "$HYPRCTL" dispatch "hl.dsp.window.move({ workspace = $(lua_quote "$mws"), follow = false, window = $(lua_quote "address:$maddr") })" >/dev/null 2>&1 || true
        done < <(printf '%s' "$moves" | python3 -c 'import json,sys
try:
    for m in json.load(sys.stdin):
        print(str(m.get("app_id","")) + "\t" + str(m.get("address","")) + "\t" + str(m.get("workspace","")))
except Exception:
    pass' 2>/dev/null)
        # Re-read clients so the moves above count as present below.
        clients=$("$HYPRCTL" -j clients 2>/dev/null) || clients="[]"
        [[ -n "$clients" ]] || clients="[]"

        # The periodic sidecar only belongs to the unnamed
        # session; a named restore must not gain today's kitty windows.
        missing_args=(missing --session "$session" --clients-json "$clients"
            --proc-root "${END4PC_PROC_ROOT:-/proc}")
        if [[ "$session" == "$SESSION_DIR/last.toml" && -f "$TERMINAL_SIDECAR" ]]; then
            missing_args+=(--extra-session "$TERMINAL_SIDECAR")
        fi
        missing=$(python3 "$LAYOUT_PY" "${missing_args[@]}" 2>/dev/null) || missing="[]"
        relaunched_this=0
        while IFS=$'\t' read -r app ws cmd; do
            [[ -n "$ws" && -n "$cmd" ]] || continue
            # Single-instance browsers restore their own remaining windows
            # after one launch; a second launch only opens another window
            # in the same browser (and used to duplicate every window).
            case "$app" in
                zen|firefox)
                    [[ -n "${launched_single[$app]:-}" ]] && continue
                    launched_single[$app]=1
                    ;;
            esac
            key="$ws|$cmd"
            [[ -n "${relaunched[$key]:-}" ]] && continue
            relaunched[$key]=1
            relaunched_this=$((relaunched_this + 1))
            # Lua form of the old `[workspace <ws> silent] <cmd>` exec rule.
            "$HYPRCTL" eval "hl.exec_cmd($(lua_quote "$cmd"), { workspace = $(lua_quote "$ws silent") })" >/dev/null 2>&1 || true
        done < <(printf '%s' "$missing" | python3 -c 'import json,sys
try:
    for w in json.load(sys.stdin):
        print(str(w.get("app_id","")) + "\t" + str(w.get("workspace","")) + "\t" + str(w.get("launch_cmd","")))
except Exception:
    pass' 2>/dev/null)

        # Nothing new relaunched: every saved window is either live or was
        # already relaunched by an earlier pass. More passes cannot help.
        if (( relaunched_this == 0 || pass >= RECONCILE_PASSES )); then break; fi
        sleep "$RECONCILE_DELAY_SEC" 2>/dev/null || sleep 1
    done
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
                save_rc=0
                save_err=$("$BIN" save 2>&1 >/dev/null) || save_rc=$?
                if [[ $save_rc -eq 0 ]]; then
                    saved=true
                    # The daemon autosaves every save_interval and again on
                    # SIGTERM, which the session teardown sends while windows
                    # are still closing. Either save can overwrite this
                    # snapshot with a partial session. Once the authoritative
                    # pre-exit snapshot exists, stop the daemon (SIGTERM would
                    # make it save; only SIGKILL prevents that).
                    "$PKILL_BIN" -KILL -x hypr-persist >/dev/null 2>&1 || true
                    # The daemon just saved without kitty/zen (excluded
                    # there); record their placement before anything
                    # overwrites it. Refresh the sidecar too, so a terminal
                    # or browser closed shortly before logout is not
                    # resurrected from a stale periodic snapshot.
                    inject_excluded "$SESSION_DIR/last.toml"
                    snapshot_excluded_sidecar >/dev/null
                    if ! write_workspace_rules "$SESSION_DIR/last.toml"; then
                        error="could not write workspace rules"
                    fi
                else
                    detail=$(printf '%s' "$save_err" | head -n 1 | cut -c1-200)
                    error="hypr-persist save failed${detail:+: $detail}"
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
        # Hold the idle inhibitor across a restore (spawn + reconcile); the
        # EXIT trap releases it on every path below. Capture the starting
        # workspace before the daemon-side restore so the trap can return
        # there even if a launched app activates anyway.
        [[ "$action" == restore ]] && capture_start_workspace
        [[ "$action" == restore ]] && inhibit_start
        [[ "$action" == restore ]] && mark_restore_started
        rc=0
        if [[ -n "$name" ]]; then
            err_out=$("$BIN" "$action" "$name" 2>&1 >/dev/null) || rc=$?
        else
            err_out=$("$BIN" "$action" 2>&1 >/dev/null) || rc=$?
        fi
        if [[ $rc -ne 0 ]]; then
            detail=$(printf '%s' "$err_out" | head -n 1 | cut -c1-200)
            emit "$(jq -nc --arg action "$action" --arg detail "$detail" \
                '{ok: false, action: $action,
                  error: ("hypr-persist action failed" + (if $detail == "" then "" else ": " + $detail end))}')"
            exit 1
        fi
        if [[ "$action" == restore ]]; then
            reconcile_restore "$SESSION_DIR/${name:-last}.toml"
        else
            inject_excluded "$SESSION_DIR/${name:-last}.toml"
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
        rc=0
        err_out=$("$BIN" delete "$name" 2>&1 >/dev/null) || rc=$?
        if [[ $rc -ne 0 ]]; then
            detail=$(printf '%s' "$err_out" | head -n 1 | cut -c1-200)
            emit "$(jq -nc --arg name "$name" --arg detail "$detail" \
                '{ok: false, action: "delete", name: $name,
                  error: ("hypr-persist action failed" + (if $detail == "" then "" else ": " + $detail end))}')"
            exit 1
        fi
        emit "$(jq -nc --arg name "$name" '{ok: true, action: "delete", name: $name}')"
        ;;

    snapshot-terminal)
        # Periodic kitty+zen sidecar for shutdown paths that skip prepare-exit.
        # Never run mid-restore: the live client list is partial then and
        # writing it would drop the pending zen/kitty entries reconcile needs.
        if restore_in_progress; then
            emit '{"ok": true, "action": "snapshot-terminal", "windows": 0, "skipped": "restore"}'
            exit 0
        fi
        windows=$(snapshot_excluded_sidecar)
        emit "$(jq -nc --argjson windows "$windows" \
            '{ok: true, action: "snapshot-terminal", windows: $windows}')"
        ;;

    inhibit-start)
        # Called from the Hyprland start handler before the daemon starts
        # restoring. Disarm the EXIT trap so the inhibitor (and the restore
        # marker that stops the shell's periodic snapshot from clobbering
        # the saved sidecar) outlives this short-lived process; reconcile/
        # restore release them when done, and RuntimeMaxSec bounds a leaked
        # inhibitor if neither runs.
        mark_restore_started
        inhibit_start
        trap - EXIT
        emit '{"ok": true, "action": "inhibit-start"}'
        ;;

    inhibit-stop)
        inhibit_stop
        trap - EXIT
        emit '{"ok": true, "action": "inhibit-stop"}'
        ;;

    start-daemon)
        # Called from the Hyprland start handler. After an SDDM restart or a
        # compositor crash the previous session's daemon can survive and
        # keep saving its stale client list into last.toml every
        # save_interval, racing this session's daemon. Kill any stale
        # instance first, then exec the real daemon (same process, so there
        # is no window where a second daemon can slip in).
        "$PKILL_BIN" -KILL -x hypr-persist >/dev/null 2>&1 || true
        if ! command -v "$BIN" >/dev/null 2>&1; then
            echo "sessionctl: hypr-persist is not installed: $BIN" >&2
            exit 1
        fi
        exec "$BIN"
        ;;

    reconcile)
        # Called from the Hyprland start handler after the daemon has
        # restored. Do not call hypr-persist restore again.
        mark_restore_started
        reconcile_restore "$SESSION_DIR/last.toml"
        emit '{"ok": true, "action": "reconcile"}'
        ;;

    *)
        emit '{"ok": false, "error": "usage: sessionctl.sh list|status|save [name]|restore [name]|delete <name>|set-restore on|off|prepare-exit on|off|snapshot-terminal|inhibit-start|inhibit-stop|start-daemon|reconcile"}'
        exit 2
        ;;
esac
