#!/usr/bin/env bash
# One-shot migration v1: drop legacy false-positive user edits.
#
# Older sync.sh versions treated generated files and Python caches as user
# edits. Remove those stale copies from the user layer so they can never be
# restored over a fresh deploy again. The new user-file registry and the hard
# exclusions in sync.sh prevent them from coming back.
set -uo pipefail

layer="${END4PC_USER_LAYER:-${END4PC_HOME:-$HOME}/.config/quickshell/end4-pC/.sync/user}"
[[ -d "$layer" ]] || exit 0

removed=0
while IFS= read -r -d '' f; do
    rel="${f#"$layer/"}"
    case "$rel" in
        quickshell/*__pycache__/*|quickshell/*.pyc|quickshell/state/*|\
        quickshell/.git/*|quickshell/defaults/*|hypr/custom/keybinds.lua|\
        hypr/*__pycache__/*|hypr/*.pyc)
            rm -f "$f"
            removed=$((removed + 1))
            ;;
    esac
done < <(find "$layer" -type f -print0 2>/dev/null)

printf '[migration v1] removed %d stale generated/cache user-layer entries\n' "$removed"
