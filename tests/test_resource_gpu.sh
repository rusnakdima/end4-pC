#!/usr/bin/env bash
# Wiring regressions for GPU reporting in the resources widget.
#
# Run:  bash tests/test_resource_gpu.sh
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="$SCRIPT_DIR/services/ResourceUsage.qml"
GPU_SCRIPT="$SCRIPT_DIR/scripts/diagnostics/gpu-usage.sh"
BAR="$SCRIPT_DIR/modules/ii/bar/Resources.qml"
POPUP="$SCRIPT_DIR/modules/ii/bar/ResourcesPopup.qml"
OVERLAY="$SCRIPT_DIR/modules/ii/overlay/resources/Resources.qml"
CONFIG="$SCRIPT_DIR/modules/common/Config.qml"
BAR_CONFIG="$SCRIPT_DIR/modules/ii/settings/pages/BarConfig.qml"
QUICK="$SCRIPT_DIR/services/SettingsQuickControls.qml"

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
check_count() {
    local label="$1" file="$2" pattern="$3" minimum="$4" found
    found=$(grep -cF -- "$pattern" "$file" || true)
    if [ "$found" -ge "$minimum" ]; then
        printf '  OK   %s (%s occurrences)\n' "$label" "$found"
    else
        printf 'FAIL: %s (expected >=%s occurrences of %q in %s, got %s)\n' "$label" "$minimum" "$pattern" "$file" "$found" >&2
        fail=1
    fi
}

# --- collector script ------------------------------------------------------
check "collector queries nvidia-smi" "$GPU_SCRIPT" 'nvidia-smi --query-gpu'
check "collector reads amdgpu busy percent" "$GPU_SCRIPT" 'gpu_busy_percent'
check "collector reads amdgpu vram" "$GPU_SCRIPT" 'mem_info_vram_used'
check "collector reads hwmon temperature" "$GPU_SCRIPT" 'temp1_input'

# --- service: parse and aggregate ------------------------------------------
check "service runs the gpu collector" "$SERVICE" 'scripts/diagnostics/gpu-usage.sh'
check "service keeps one entry per gpu" "$SERVICE" 'property var gpus'
check "service exposes gpu presence" "$SERVICE" 'property bool hasGpu'
check "service exposes gpu usage" "$SERVICE" 'property real gpuUsage'
check "service exposes gpu temperature" "$SERVICE" 'property real gpuTemperature'
check "service exposes gpu vram" "$SERVICE" 'property real gpuMemoryTotal'
check "service exposes gpu max string" "$SERVICE" 'property string maxAvailableGpuString'
check "service exposes gpu history" "$SERVICE" 'property list<real> gpuUsageHistory'
check "service parses collector lines" "$SERVICE" 'function parseGpuOutput'
check "service samples gpu history" "$SERVICE" 'updateGpuUsageHistory()'
check "gpu polled on the shared timer" "$SERVICE" 'gpuProc.running = true'

# --- bar: one GPU entry in each of the four layouts ------------------------
check_count "bar has four GPU entries" "$BAR" 'label: "GPU"' 4
check_count "bar reads gpu percentage" "$BAR" 'ResourceUsage.gpuUsage' 4
check_count "bar honours gpu visibility toggle" "$BAR" 'Config.options.bar.resources.alwaysShowGpu' 4
check_count "bar honours gpu warning threshold" "$BAR" 'Config.options.bar.resources.gpuWarningThreshold' 4

# --- popup and overlay -----------------------------------------------------
check "popup repeats over the gpus" "$POPUP" 'model: ResourceUsage.gpus'
check "popup card reads per-gpu usage" "$POPUP" 'value: modelData.usage'
check "popup card shows vram figures" "$POPUP" 'root.formatKB(modelData.memoryUsed)'
check "overlay has a GPU tab" "$OVERLAY" 'Translation.tr("GPU")'
check "overlay tab reads gpu history" "$OVERLAY" 'ResourceUsage.gpuUsageHistory'
check "overlay tab reads gpu max string" "$OVERLAY" 'ResourceUsage.maxAvailableGpuString'

# --- config and settings surfaces ------------------------------------------
check "config has gpu visibility default" "$CONFIG" 'property bool alwaysShowGpu'
check "config has gpu warning default" "$CONFIG" 'property int gpuWarningThreshold'
check "settings has GPU toggle" "$BAR_CONFIG" 'barOptions.resources.alwaysShowGpu'
check "quick settings has GPU toggle" "$QUICK" '"bar:GPU": root.optionSwitch("bar.resources.alwaysShowGpu")'

# --- live collector output (format must always hold) ----------------------
if [ -r "$GPU_SCRIPT" ]; then
    output=$(bash "$GPU_SCRIPT" 2>/dev/null)
    if [ -z "$output" ]; then
        printf '  OK   host exposes no readable GPU; live check N/A\n'
    else
        bad=0
        while IFS= read -r line; do
            fields=$(awk -F'|' '{print NF}' <<<"$line")
            if [ "$fields" -ne 6 ] || ! [[ "$line" =~ ^[a-z]+\|[^|]+\|[0-9]+\|[0-9]+\|[0-9]+\|[0-9]+$ ]]; then
                printf 'FAIL: malformed collector line: %s\n' "$line" >&2
                bad=1
            fi
        done <<<"$output"
        if [ "$bad" -eq 0 ]; then
            printf '  OK   collector output parses as vendor|name|usage|vramUsed|vramTotal|temp\n'
        else
            fail=1
        fi
        if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
            if grep -q '^nvidia|' <<<"$output"; then
                printf '  OK   nvidia gpu reported through nvidia-smi\n'
            else
                printf 'FAIL: nvidia-smi lists a GPU but the collector did not report it\n' >&2
                fail=1
            fi
        fi
        if compgen -G '/sys/class/drm/card*/device/gpu_busy_percent' >/dev/null; then
            drm_count=0
            for busy_file in /sys/class/drm/card*/device/gpu_busy_percent; do
                [ -r "$busy_file" ] && drm_count=$((drm_count + 1))
            done
            reported_drm=$(grep -cv '^nvidia|' <<<"$output")
            if [ "$reported_drm" -ge "$drm_count" ]; then
                printf '  OK   %s drm gpu(s) reported through sysfs\n' "$drm_count"
            else
                printf 'FAIL: %s DRM GPU(s) expose gpu_busy_percent but only %s were reported\n' "$drm_count" "$reported_drm" >&2
                fail=1
            fi
        fi
    fi
else
    printf 'FAIL: collector script is not readable\n' >&2
    fail=1
fi

if [ "$fail" -eq 0 ]; then
    printf 'resource gpu wiring: PASS\n'
else
    printf 'resource gpu wiring: FAIL\n' >&2
fi
exit "$fail"
