#!/usr/bin/env bash
#
# deploy-terminal-rules.sh — one idempotent deploy step for the terminal
# window rule. Called by both install.sh and sync.sh so a re-sync keeps the
# live-only ~/.config/hypr/hyprland/rules.lua patched.
#
# It touches only that file; it never reloads Hyprland or the shell.
#
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PROG=${0##*/}

usage() {
    cat <<EOF
Usage: $PROG [OPTIONS]
  --source-dir DIR   Checkout root (default: two levels above this script).
  --target-home DIR  User home to deploy into (default: \$HOME).
  --target-user NAME Owner for the patched file when running as root.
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
patch="$source_dir/scripts/hyprland/patch-terminal-rules.py"
rules="$target_home/.config/hypr/hyprland/rules.lua"

if [[ ! -f "$rules" ]]; then
    echo "[terminal-rules] WARN: $rules not found; terminal rule not configured" >&2
    exit 0
fi

if [[ $dry_run -eq 1 ]]; then
    echo "[terminal-rules] DRY RUN: would patch $rules"
    exit 0
fi

python3 "$patch" --file "$rules"

if [[ $(id -u) -eq 0 && -n "$target_user" && "$target_user" != root ]] \
        && id "$target_user" &>/dev/null; then
    chown "$target_user:" "$rules" 2>/dev/null || true
fi
