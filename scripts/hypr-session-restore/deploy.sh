#!/usr/bin/env bash
#
# deploy.sh — one idempotent deploy step for hypr-persist.
#
# Called by both install.sh and sync.sh so a full re-sync enables session
# restore exactly like a fresh install. It patches Hyprland's execs.lua and
# seeds ~/.config/hypr/hypr-persist.toml once; user edits are never replaced.
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROG=${0##*/}

usage() {
    cat <<EOF
Usage: $PROG [OPTIONS]
  --source-dir DIR   Checkout root (default: two levels above this script).
  --target-home DIR  User home to deploy into (default: \$HOME).
  --target-user NAME Owner for seeded files when running as root.
  --dry-run          Print actions without writing anything.
EOF
}

source_dir="$SCRIPT_DIR/../.."
target_home="${HOME:-/tmp}"
target_user=""
dry_run=0

while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --source-dir=*) source_dir="${1#*=}" ;;
        --source-dir) source_dir="${2:?--source-dir needs a value}"; shift ;;
        --target-home=*) target_home="${1#*=}" ;;
        --target-home) target_home="${2:?--target-home needs a value}"; shift ;;
        --target-user=*) target_user="${1#*=}" ;;
        --target-user) target_user="${2:?--target-user needs a value}"; shift ;;
        --dry-run) dry_run=1 ;;
        --) shift; break ;;
        -*) printf '%s: unknown option: %s\n' "$PROG" "$1" >&2; exit 2 ;;
        *) printf '%s: unexpected argument: %s\n' "$PROG" "$1" >&2; exit 2 ;;
    esac
    shift
done

source_dir=$(cd "$source_dir" && pwd)
patch="$source_dir/scripts/hyprland/patch-session-restore.py"
workspace_patch="$source_dir/scripts/hyprland/patch-session-workspaces.py"
gesture_patch="$source_dir/scripts/hyprland/patch-click-gestures.py"
template="$source_dir/defaults/hypr/hypr-persist.toml"

execs="$target_home/.config/hypr/hyprland/execs.lua"
if [[ -f "$execs" ]]; then
    if [[ $dry_run -eq 1 ]]; then
        echo "[session-restore] DRY RUN: would patch $execs"
    else
        python3 "$patch" --file "$execs"
    fi
else
    echo "[session-restore] WARN: $execs not found; autostart not added" >&2
fi

# Generated workspace→monitor rules must be loaded at compositor start.
hyprland_lua="$target_home/.config/hypr/hyprland.lua"
if [[ -f "$hyprland_lua" ]]; then
    if [[ $dry_run -eq 1 ]]; then
        echo "[session-restore] DRY RUN: would patch $hyprland_lua"
    else
        python3 "$workspace_patch" --file "$hyprland_lua"
    fi
else
    echo "[session-restore] WARN: $hyprland_lua not found; workspace bindings not loaded" >&2
fi

# Alt + 3/4/5-finger hooks for the PowerToys-style click ripple.
if [[ -f "$hyprland_lua" ]]; then
    if [[ $dry_run -eq 1 ]]; then
        echo "[session-restore] DRY RUN: would patch gesture hooks in $hyprland_lua"
    else
        python3 "$gesture_patch" --file "$hyprland_lua"
    fi
fi

dest="$target_home/.config/hypr/hypr-persist.toml"
if [[ -f "$template" ]]; then
    if [[ -f "$dest" ]]; then
        echo "[session-restore] $dest already exists; keeping user edits"
    elif [[ $dry_run -eq 1 ]]; then
        echo "[session-restore] DRY RUN: would seed $dest"
    else
        mkdir -p "$(dirname "$dest")"
        install -Dm644 "$template" "$dest"
        if [[ $(id -u) -eq 0 && -n "$target_user" && "$target_user" != root ]] \
                && id "$target_user" &>/dev/null; then
            chown "$target_user:" "$dest" 2>/dev/null || true
        fi
        echo "[session-restore] Seeded $dest"
    fi
else
    echo "[session-restore] WARN: template not found at $template" >&2
fi
