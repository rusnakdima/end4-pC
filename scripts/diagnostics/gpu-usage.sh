#!/usr/bin/env bash
# Print one line per GPU with live usage figures:
#
#   vendor|name|usage%|vramUsedKB|vramTotalKB|tempC
#
# NVIDIA cards are queried through nvidia-smi. Every other GPU is read from
# the DRM sysfs attributes the kernel driver exposes (amdgpu, xe, ...), so no
# extra tooling is needed there. A GPU that exposes none of these stays out of
# the list rather than being reported as a fake 0%.
set -u

emit() { # vendor name usage mem_used_kb mem_total_kb temp_c
    printf '%s|%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$5" "$6"
}

trim() {
    local value=$1
    value=${value#"${value%%[![:space:]]*}"}
    value=${value%"${value##*[![:space:]]}"}
    printf '%s' "$value"
}

if command -v nvidia-smi >/dev/null 2>&1; then
    nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu \
        --format=csv,noheader,nounits 2>/dev/null |
    while IFS=',' read -r name util used total temp; do
        name=$(trim "$name")
        # nvidia-smi may answer "[N/A]", "[Not Supported]" or a float
        # temperature (61.94): keep the integer part and drop the rest.
        util=${util%%.*}; used=${used%%.*}
        total=${total%%.*}; temp=${temp%%.*}
        util=${util//[^0-9]/}; used=${used//[^0-9]/}
        total=${total//[^0-9]/}; temp=${temp//[^0-9]/}
        util=${util:-0}; used=${used:-0}; total=${total:-0}; temp=${temp:-0}
        # MiB -> KiB, matching the sysfs branch.
        emit nvidia "${name:-NVIDIA GPU}" "$util" "$((used * 1024))" "$((total * 1024))" "$temp"
    done
fi

for dev in /sys/class/drm/card*/device; do
    [ -r "$dev/gpu_busy_percent" ] || continue

    driver=$(sed -n 's/^DRIVER=//p' "$dev/uevent" 2>/dev/null | head -n1)
    slot=$(sed -n 's/^PCI_SLOT_NAME=//p' "$dev/uevent" 2>/dev/null | head -n1)

    name=""
    if command -v lspci >/dev/null 2>&1 && [ -n "$slot" ]; then
        name=$(lspci -s "$slot" 2>/dev/null | sed -E \
            -e 's/^[[:xdigit:]]+:[[:xdigit:].]+ [^:]+: //' \
            -e 's/^(Advanced Micro Devices, Inc\. \[AMD\/ATI\]|NVIDIA Corporation|Intel Corporation|Intel) //' \
            -e 's/ \(rev [0-9a-f]+\)$//')
    fi
    [ -n "$name" ] || name=${driver:-GPU}

    busy=$(cat "$dev/gpu_busy_percent" 2>/dev/null || echo 0)
    used=$(cat "$dev/mem_info_vram_used" 2>/dev/null || echo 0)
    total=$(cat "$dev/mem_info_vram_total" 2>/dev/null || echo 0)
    temp=0
    for sensor in "$dev"/hwmon/hwmon*/temp1_input; do
        [ -r "$sensor" ] || continue
        temp=$(cat "$sensor" 2>/dev/null || echo 0)
        break
    done

    busy=${busy//[^0-9]/}; used=${used//[^0-9]/}; total=${total//[^0-9]/}; temp=${temp//[^0-9]/}
    busy=${busy:-0}; used=${used:-0}; total=${total:-0}; temp=${temp:-0}
    emit "${driver:-gpu}" "$name" "$busy" "$((used / 1024))" "$((total / 1024))" "$((temp / 1000))"
done
