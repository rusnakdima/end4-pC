#!/usr/bin/env bash
# Test scripts/hyprland/deploy-session-env.sh against a temporary home.
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
deploy="$repo/scripts/hyprland/deploy-session-env.sh"
fail=0

if [[ ! -f "$deploy" ]]; then
    echo "FAIL: missing $deploy" >&2
    exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
home="$tmp/home"
execs="$home/.config/hypr/hyprland/execs.lua"
mkdir -p "$(dirname "$execs")"
cat > "$execs" <<'LUA'
hl.on("hyprland.start", function ()
    hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP") -- Some fix idk
end)
LUA

dry_out=$(bash "$deploy" --source-dir "$repo" --target-home "$home" --dry-run 2>&1) || {
    echo "FAIL: dry run exited non-zero: $dry_out" >&2
    fail=1
}
if [[ "$dry_out" != *"DRY RUN"* ]]; then
    echo "FAIL: dry run did not report its plan: $dry_out" >&2
    fail=1
fi
if ! grep -q 'dbus-update-activation-environment' "$execs"; then
    echo "FAIL: dry run modified execs.lua" >&2
    fail=1
fi

if ! bash "$deploy" --source-dir "$repo" --target-home "$home" >/dev/null 2>&1; then
    echo "FAIL: deploy exited non-zero" >&2
    fail=1
fi
if ! grep -q 'sync-session-env.sh' "$execs"; then
    echo "FAIL: deploy did not add the session environment helper" >&2
    fail=1
fi
if grep -q 'dbus-update-activation-environment' "$execs"; then
    echo "FAIL: deploy left the partial dbus-update line in place" >&2
    fail=1
fi

if ! bash "$deploy" --source-dir "$repo" --target-home "$home" >/dev/null 2>&1; then
    echo "FAIL: second deploy exited non-zero" >&2
    fail=1
fi
count=$(grep -c 'sync-session-env.sh' "$execs")
if [[ "$count" -ne 1 ]]; then
    echo "FAIL: second deploy duplicated the helper ($count references)" >&2
    fail=1
fi

# A missing execs.lua is not an install error: the installer may run before
# the upstream Hyprland config exists.
empty_home="$tmp/empty-home"
if ! out=$(bash "$deploy" --source-dir "$repo" --target-home "$empty_home" 2>&1); then
    echo "FAIL: missing execs.lua must not fail the deploy: $out" >&2
    fail=1
elif [[ "$out" != *"not found"* ]]; then
    echo "FAIL: missing execs.lua was not reported: $out" >&2
    fail=1
fi

exit "$fail"
