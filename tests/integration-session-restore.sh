#!/usr/bin/env bash
#
# Integration test for the end4-pC hypr-persist session restore.
#
# Starts a nested Hyprland inside the current Wayland session, opens two
# windows on workspaces 2 and 3, saves the session, exits that compositor,
# then starts a new Hyprland with no app autostart entries. The only way the
# two windows can reappear is hypr-persist restoring the saved session.
#
# Requirements: Hyprland, hyprctl, hypr-persist, kitty, jq, and a Wayland
# session to nest inside. Exits 77 when those requirements are missing.
#
# Usage: tests/integration-session-restore.sh
#
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

for cmd in Hyprland hyprctl hypr-persist kitty jq; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "SKIP: $cmd is not installed" >&2
        exit 77
    fi
done

if [[ $(id -u) -eq 0 ]]; then
    echo "SKIP: run this test as the desktop user, not root" >&2
    exit 77
fi

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
HOST_DISPLAY="${WAYLAND_DISPLAY:-}"
if [[ -z "$HOST_DISPLAY" ]]; then
    for socket in "$RUNTIME_DIR"/wayland-*; do
        [[ -S "$socket" ]] || continue
        HOST_DISPLAY="${socket##*/}"
        break
    done
fi
if [[ -z "$HOST_DISPLAY" || ! -S "$RUNTIME_DIR/$HOST_DISPLAY" ]]; then
    echo "SKIP: no host Wayland session found" >&2
    exit 77
fi

TMP=$(mktemp -d /tmp/end4pc-restore-test.XXXXXX)
HOME_DIR="$TMP/home"
HYPR_DIR="$HOME_DIR/.config/hypr/hyprland"
mkdir -p "$HYPR_DIR" "$HOME_DIR/.local/share/applications" "$HOME_DIR/.cache"

HYPR_PID=""
HYPR_SIG=""
SECOND_HYPR_PID=""
SECOND_SIG=""
PREEXISTING_DAEMONS=$(pgrep -x hypr-persist 2>/dev/null || true)

kill_new_daemons() {
    local pid
    for pid in $(pgrep -x hypr-persist 2>/dev/null || true); do
        if [[ " $PREEXISTING_DAEMONS " != *" $pid "* ]]; then
            kill -TERM "$pid" 2>/dev/null || true
        fi
    done
}

cleanup() {
    set +e
    [[ -n "$SECOND_HYPR_PID" ]] && kill -TERM "$SECOND_HYPR_PID" 2>/dev/null
    [[ -n "$HYPR_PID" ]] && kill -TERM "$HYPR_PID" 2>/dev/null
    kill_new_daemons
    pkill -f 'kitty --class restore-one' 2>/dev/null
    pkill -f 'kitty --class restore-two' 2>/dev/null
    rm -rf "$TMP"
}
trap cleanup EXIT

write_hyprland_lua() {
    cat > "$HOME_DIR/.config/hypr/hyprland.lua" <<'EOF'
hl.monitor({ output = "", mode = "1920x1080@60", position = "0x0", scale = 1 })
dofile(os.getenv("HOME") .. "/.config/hypr/hyprland/execs.lua")
EOF
}

write_apps() {
    cat > "$HOME_DIR/.local/share/applications/restore-one.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Restore One
Exec=/usr/bin/kitty --class restore-one --title restore-one -e sleep 120
StartupWMClass=restore-one
EOF
    cat > "$HOME_DIR/.local/share/applications/restore-two.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Restore Two
Exec=/usr/bin/kitty --class restore-two --title restore-two -e sleep 120
StartupWMClass=restore-two
EOF
}

start_hyprland() {
    local log="$1"
    local before="$2"
    local env_args=(
        "HOME=$HOME_DIR"
        "XDG_CONFIG_HOME=$HOME_DIR/.config"
        "XDG_DATA_HOME=$HOME_DIR/.local/share"
        "XDG_CACHE_HOME=$HOME_DIR/.cache"
        "XDG_RUNTIME_DIR=$RUNTIME_DIR"
        "XDG_SESSION_TYPE=wayland"
        "XDG_CURRENT_DESKTOP=Hyprland"
        "WAYLAND_DISPLAY=$HOST_DISPLAY"
        "AQ_BACKENDS=wayland"
        "AQ_NO_KMS_REQUIREMENT=1"
        "LIBGL_ALWAYS_SOFTWARE=1"
    )
    env "${env_args[@]}" Hyprland \
        --config "$HOME_DIR/.config/hypr/hyprland.lua" >"$log" 2>&1 &
    local pid=$!
    local sig=""
    for _ in $(seq 1 100); do
        sig=$(comm -13 <(printf '%s\n' "$before" | sort) \
            <(ls -1 "$RUNTIME_DIR/hypr" 2>/dev/null | sort) | head -n 1)
        [[ -n "$sig" ]] && break
        sleep 0.1
    done
    if [[ -z "$sig" ]]; then
        echo "FAIL: Hyprland did not create an instance socket" >&2
        tail -n 40 "$log" >&2
        exit 1
    fi
    echo "$pid:$sig"
}

hyprctl_for() {
    local sig="$1"
    shift
    env XDG_RUNTIME_DIR="$RUNTIME_DIR" HYPRLAND_INSTANCE_SIGNATURE="$sig" hyprctl "$@"
}

hypr_persist_for() {
    local sig="$1"
    shift
    env HOME="$HOME_DIR" \
        XDG_CONFIG_HOME="$HOME_DIR/.config" \
        XDG_DATA_HOME="$HOME_DIR/.local/share" \
        XDG_CACHE_HOME="$HOME_DIR/.cache" \
        XDG_RUNTIME_DIR="$RUNTIME_DIR" \
        HYPRLAND_INSTANCE_SIGNATURE="$sig" \
        hypr-persist "$@"
}

wait_for_clients() {
    local sig="$1"
    local expected="$2"
    local deadline=$((SECONDS + 30))
    while (( SECONDS < deadline )); do
        local count
        count=$(hyprctl_for "$sig" -j clients 2>/dev/null \
            | jq '[.[] | select(.class == "restore-one" or .class == "restore-two")] | length' 2>/dev/null || echo 0)
        [[ "$count" -ge "$expected" ]] && return 0
        sleep 0.5
    done
    return 1
}

move_to_workspace() {
    local sig="$1" class="$2" workspace="$3"
    hyprctl_for "$sig" dispatch \
        "hl.dsp.window.move({ workspace = \"$workspace\", follow = false, window = \"class:$class\" })" \
        >/dev/null
}

assert_workspace() {
    local sig="$1" class="$2" workspace="$3"
    local actual
    actual=$(hyprctl_for "$sig" -j clients \
        | jq -r --arg class "$class" '.[] | select(.class == $class) | .workspace.name' \
        | head -n 1)
    if [[ "$actual" != "$workspace" ]]; then
        echo "FAIL: $class is on workspace '${actual:-missing}', expected $workspace" >&2
        hyprctl_for "$sig" -j clients | jq -r '.[] | "\(.class) ws=\(.workspace.name)"' >&2
        return 1
    fi
}

echo "== preparation =="
write_hyprland_lua
write_apps

# The real deploy helper seeds hypr-persist.toml and patches execs.lua with
# the managed Hyprland start block.
cat > "$HYPR_DIR/execs.lua" <<'EOF'
hl.on("hyprland.start", function()
    hl.exec_cmd("kitty --class restore-one --title restore-one -e sleep 120")
    hl.exec_cmd("kitty --class restore-two --title restore-two -e sleep 120")
end)
EOF
bash "$REPO/scripts/hypr-session-restore/deploy.sh" \
    --source-dir "$REPO" --target-home "$HOME_DIR" >/dev/null
if ! grep -q 'hl.on("hyprland.start"' "$HYPR_DIR/execs.lua" \
        || ! grep -q 'hl.exec_cmd("hypr-persist")' "$HYPR_DIR/execs.lua"; then
    echo "FAIL: deploy.sh did not add the hypr-persist start block" >&2
    cat "$HYPR_DIR/execs.lua" >&2
    exit 1
fi

# Keep the test quick; the daemon otherwise saves every 60 seconds.
sed -i 's/^save_interval = 60/save_interval = 5/' "$HOME_DIR/.config/hypr/hypr-persist.toml"

echo "== first Hyprland instance: open two windows =="
BEFORE=$(ls -1 "$RUNTIME_DIR/hypr" 2>/dev/null || true)
started=$(start_hyprland "$TMP/first.log" "$BEFORE")
HYPR_PID="${started%%:*}"
HYPR_SIG="${started##*:}"
if ! wait_for_clients "$HYPR_SIG" 2; then
    echo "FAIL: the two test windows did not open" >&2
    tail -n 60 "$TMP/first.log" >&2
    exit 1
fi
move_to_workspace "$HYPR_SIG" restore-one 2
move_to_workspace "$HYPR_SIG" restore-two 3
sleep 1
assert_workspace "$HYPR_SIG" restore-one 2
assert_workspace "$HYPR_SIG" restore-two 3

hypr_persist_for "$HYPR_SIG" save last >/dev/null

echo "== helper sees the saved session =="
HELPER_JSON=$(env HOME="$HOME_DIR" XDG_CONFIG_HOME="$HOME_DIR/.config" \
    XDG_DATA_HOME="$HOME_DIR/.local/share" \
    HYPERSIST_SESSION_DIR="$HOME_DIR/.local/share/hypr-persist/sessions" \
    bash "$REPO/scripts/hypr-session-restore/sessionctl.sh" list)
echo "$HELPER_JSON" | jq -e '.ok == true and any(.sessions[]; .name == "last")' >/dev/null \
    || { echo "FAIL: sessionctl.sh did not list the saved session: $HELPER_JSON" >&2; exit 1; }

echo "== stop the first instance =="
kill -TERM "$HYPR_PID" 2>/dev/null || true
wait "$HYPR_PID" 2>/dev/null || true
kill_new_daemons
pkill -f 'kitty --class restore-one' 2>/dev/null || true
pkill -f 'kitty --class restore-two' 2>/dev/null || true
sleep 1

echo "== second Hyprland instance: restore with no app autostart =="
cat > "$HYPR_DIR/execs.lua" <<'EOF'
hl.on("hyprland.start", function()
end)
EOF
bash "$REPO/scripts/hypr-session-restore/deploy.sh" \
    --source-dir "$REPO" --target-home "$HOME_DIR" >/dev/null
BEFORE=$(ls -1 "$RUNTIME_DIR/hypr" 2>/dev/null || true)
started=$(start_hyprland "$TMP/second.log" "$BEFORE")
SECOND_HYPR_PID="${started%%:*}"
SECOND_SIG="${started##*:}"
if ! wait_for_clients "$SECOND_SIG" 2; then
    echo "FAIL: session restore did not reopen both windows" >&2
    tail -n 80 "$TMP/second.log" >&2
    exit 1
fi
assert_workspace "$SECOND_SIG" restore-one 2
assert_workspace "$SECOND_SIG" restore-two 3

echo "PASS: hypr-persist restored two windows on workspaces 2 and 3"
