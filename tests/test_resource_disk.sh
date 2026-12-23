#!/usr/bin/env bash
# Wiring regressions for per-disk resource reporting.
#
# Run:  bash tests/test_resource_disk.sh
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="$SCRIPT_DIR/services/ResourceUsage.qml"
POPUP="$SCRIPT_DIR/modules/ii/bar/ResourcesPopup.qml"

fail=0
check() {
    local label="$1" file="$2" pattern="$3"
    if grep -qF -- "$pattern" "$file"; then
        printf '  OK   %s\n' "$label"
    else
        printf 'FAIL: %s (missing %q in %s)\n' "$label" "$pattern" "$file" >&2
        fail=1
    fi
}

# --- service: list every mounted block device ------------------------------
check "service queries all filesystems" "$SERVICE" '"df", "-kP"'
check "service excludes tmpfs" "$SERVICE" '"-x", "tmpfs"'
check "service excludes devtmpfs" "$SERVICE" '"-x", "devtmpfs"'
check "service excludes squashfs" "$SERVICE" '"-x", "squashfs"'
check "service excludes overlay" "$SERVICE" '"-x", "overlay"'
check "service keeps one entry per disk" "$SERVICE" 'property var disks'
check "service keeps only block devices" "$SERVICE" 'source.startsWith("/dev/")'
check "service skips loop devices" "$SERVICE" 'source.startsWith("/dev/loop")'
check "service reads the mount point" "$SERVICE" 'mount: fields.slice(5).join(" ")'
check "service aggregates from the root mount" "$SERVICE" 'disk.mount === "/"'

# --- service: one entry per physical drive ---------------------------------
check "service keeps one entry per drive" "$SERVICE" 'property var drives'
check "service lists drives from lsblk" "$SERVICE" 'command: ["lsblk", "-b", "-J"'
check "service parses lsblk JSON" "$SERVICE" 'JSON.parse(stream ?? "{}")'
check "service collects nested mount points" "$SERVICE" 'function collectMounts'
check "service rebuilds drive usage" "$SERVICE" 'function updateDrives'
check "service excludes boot from drive usage" "$SERVICE" 'mount === "/boot"'
check "service matches filesystems to drives by mount" "$SERVICE" 'disks.find(disk => disk.mount === mount)'
check "service polls drives with the disk tick" "$SERVICE" 'lsblkProc.running = true'

# --- popup: separate cards for drives and partitions -----------------------
check "popup lays the disks out in a grid" "$POPUP" 'Grid {'
check "popup repeats over the drives" "$POPUP" 'model: ResourceUsage.drives'
check "popup hides the boot partition" "$POPUP" 'ResourceUsage.disks.filter(disk => disk.mount !== "/boot")'
check "drive card is labelled by device" "$POPUP" 'label: modelData.name'
check "drive card shows GB sizes" "$POPUP" 'root.formatKB(modelData.used) + " / " + root.formatKB(modelData.size)'
check "partition card is labelled by mount" "$POPUP" 'label: modelData.mount'
check "partition card shows GB sizes" "$POPUP" 'root.formatKB(modelData.used) + " / " + root.formatKB(modelData.total)'

# --- live df output (parse basis must always hold) -------------------------
output=$(df -kP -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null)
if [ -z "$output" ]; then
    printf 'FAIL: df produced no output\n' >&2
    fail=1
else
    bad=0
    seen=0
    while IFS= read -r line; do
        source=${line%% *}
        [[ "$source" == /dev/* && "$source" != /dev/loop* ]] || continue
        seen=$((seen + 1))
        if ! awk '{exit !(NF >= 6 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ && $5 ~ /^[0-9]+%$/)}' <<<"$line"; then
            printf 'FAIL: unparsable df line: %s\n' "$line" >&2
            bad=1
        fi
    done <<<"$output"
    if [ "$bad" -eq 0 ]; then
        printf '  OK   %s block device(s) parse as source/total/used/avail/capacity/mount\n' "$seen"
    else
        fail=1
    fi
    root_line=$(grep -E ' /$' <<<"$output" | head -1)
    if [ -n "$root_line" ]; then
        printf '  OK   root filesystem present for the aggregate: %s\n' "$root_line"
    else
        printf 'FAIL: no root filesystem line for the aggregate\n' >&2
        fail=1
    fi
fi

# --- live lsblk output (drive list basis must always hold) ----------------
if lsblk -b -J -o NAME,SIZE,TYPE,MOUNTPOINTS >/dev/null 2>&1; then
    printf '  OK   lsblk JSON drive list is available\n'
else
    printf 'FAIL: lsblk cannot produce the JSON drive list\n' >&2
    fail=1
fi

if [ "$fail" -eq 0 ]; then
    printf 'resource disk wiring: PASS\n'
else
    printf 'resource disk wiring: FAIL\n' >&2
fi
exit "$fail"
