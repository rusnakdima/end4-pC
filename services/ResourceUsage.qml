pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Simple polled resource usage service with RAM, Swap, Zram, CPU, Disk and
 * GPU usage. Swap figures exclude zram devices so the two are reported
 * separately. GPUs are listed individually (see scripts/diagnostics/gpu-usage.sh)
 * with the bar-facing aggregates taking the busiest card.
 */
Singleton {
    id: root
    property real memoryTotal: 1
    property real memoryFree: 0
    property real memoryUsed: memoryTotal - memoryFree
    property real memoryUsedPercentage: memoryUsed / memoryTotal
    property real swapTotal: 0
    property real swapFree: 0
    property real swapUsed: swapTotal - swapFree
    property real swapUsedPercentage: swapTotal > 0 ? (swapUsed / swapTotal) : 0
    property real zramTotal: 0
    property real zramFree: 0
    property real zramUsed: zramTotal - zramFree
    property real zramUsedPercentage: zramTotal > 0 ? (zramUsed / zramTotal) : 0
    readonly property bool hasSwap: swapTotal > 0
    readonly property bool hasZram: zramTotal > 0
    property real cpuUsage: 0
    property var previousCpuStats

    property string maxAvailableMemoryString: kbToGbString(ResourceUsage.memoryTotal)
    property string maxAvailableSwapString: kbToGbString(ResourceUsage.swapTotal)
    property string maxAvailableZramString: kbToGbString(ResourceUsage.zramTotal)
    property string maxAvailableCpuString: "--"

    readonly property int historyLength: Config?.options.resources.historyLength ?? 60
    property list<real> cpuUsageHistory: []
    property list<real> memoryUsageHistory: []
    property list<real> swapUsageHistory: []
    property list<real> zramUsageHistory: []

    property real cpuTemp: 0

    property int diskTick: 0
    property int consumers: 0
    property real diskTotal: 1
    property real diskUsed: 0
    property real diskFree: 0
    property real diskUsedPercentage: diskTotal > 0 ? diskUsed / diskTotal : 0
    property list<real> diskUsageHistory: []
    property string maxAvailableDiskString: kbToGbString(diskTotal)

    property string thermalPath: ""

    // One entry per GPU: { vendor, name, usage, memoryUsed, memoryTotal, temperature }.
    // memory values are KiB; usage is 0..1.
    property var gpus: []
    readonly property bool hasGpu: gpus.length > 0
    readonly property real gpuUsage: maxGpuValue("usage")
    readonly property real gpuTemperature: maxGpuValue("temperature")
    readonly property real gpuMemoryUsed: sumGpuValue("memoryUsed")
    readonly property real gpuMemoryTotal: sumGpuValue("memoryTotal")
    readonly property string maxAvailableGpuString: gpuMemoryTotal > 0 ? kbToGbString(gpuMemoryTotal) : "--"
    property list<real> gpuUsageHistory: []

    Process {
        id: findThermalPathProc
        running: true
        command: ["sh", "-c", "for h in /sys/class/hwmon/hwmon*; do [ -d \"$h\" ] || continue; for l in \"$h\"/temp*_label; do [ -f \"$l\" ] || continue; if grep -qE 'Package id 0|Tctl|Tdie' \"$l\" 2>/dev/null; then inp=\"${l%_label}_input\"; [ -f \"$inp\" ] && echo \"$inp\" && exit 0; fi; done; done; for z in /sys/class/thermal/thermal_zone*; do [ -d \"$z\" ] || continue; type=$(cat \"$z/type\" 2>/dev/null); case \"$type\" in x86_pkg_temp|cpu*|TCPU) [ -f \"$z/temp\" ] && echo \"$z/temp\" && exit 0;; esac; done; for t in /sys/class/hwmon/hwmon*/temp1_input /sys/class/thermal/thermal_zone0/temp; do [ -f \"$t\" ] && echo \"$t\" && exit 0; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const foundPath = text.trim();
                if (foundPath.length > 0) {
                    root.thermalPath = foundPath;
                    fileTemp.reload();
                }
            }
        }
    }

    FileView {
        id: fileTemp
        path: root.thermalPath
        printErrors: false
        onLoaded: {
            const raw = parseFloat(fileTemp.text().trim());
            if (!isNaN(raw) && raw > 0) {
                root.cpuTemp = raw > 200 ? Math.round(raw / 100) / 10 : raw;
            }
        }
    }

    Process {
        id: tempProcFallback
        command: ["bash", "-c", "sensors 2>/dev/null | grep -E 'Package id 0|Tctl|Tdie' | grep -oP '\\+\\K[0-9.]+(?=°C)' | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parsed = parseFloat(text.trim());
                if (!isNaN(parsed) && parsed > 0) {
                    root.cpuTemp = parsed;
                }
            }
        }
    }

    Process {
        id: diskProc
        command: ["df", "-k", "/"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n");
                if (lines.length >= 2) {
                    const parts = lines[1].trim().split(/\s+/).map(Number);
                    if (parts.length >= 4) {
                        root.diskTotal = parts[1];
                        root.diskUsed  = parts[2];
                        root.diskFree  = parts[3];
                    }
                }
            }
        }
    }

    Process {
        id: gpuProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: ["bash", Quickshell.shellPath("scripts/diagnostics/gpu-usage.sh")]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                root.gpus = root.parseGpuOutput(text)
            }
        }
    }

    function maxGpuValue(key) {
        let max = 0
        for (let i = 0; i < gpus.length; i++)
            max = Math.max(max, gpus[i][key] ?? 0)
        return max
    }

    function sumGpuValue(key) {
        let sum = 0
        for (let i = 0; i < gpus.length; i++)
            sum += gpus[i][key] ?? 0
        return sum
    }

    function parseGpuOutput(stream) {
        const parsed = []
        const lines = (stream ?? "").trim().split("\n")
        for (let i = 0; i < lines.length; i++) {
            if (!lines[i]) continue
            const fields = lines[i].split("|")
            if (fields.length < 6) continue
            parsed.push({
                vendor: fields[0],
                name: fields[1],
                usage: Math.max(0, Math.min(1, (Number(fields[2]) || 0) / 100)),
                memoryUsed: Number(fields[3]) || 0,
                memoryTotal: Number(fields[4]) || 0,
                temperature: Number(fields[5]) || 0
            })
        }
        return parsed
    }

    function kbToGbString(kb) {
        return (kb / (1024 * 1024)).toFixed(1) + " GB"
    }

    function updateMemoryUsageHistory() {
        memoryUsageHistory = [...memoryUsageHistory, memoryUsedPercentage]
        if (memoryUsageHistory.length > historyLength) memoryUsageHistory.shift()
    }
    function updateSwapUsageHistory() {
        swapUsageHistory = [...swapUsageHistory, swapUsedPercentage]
        if (swapUsageHistory.length > historyLength) swapUsageHistory.shift()
    }
    function updateZramUsageHistory() {
        zramUsageHistory = [...zramUsageHistory, zramUsedPercentage]
        if (zramUsageHistory.length > historyLength) zramUsageHistory.shift()
    }
    function updateCpuUsageHistory() {
        cpuUsageHistory = [...cpuUsageHistory, cpuUsage]
        if (cpuUsageHistory.length > historyLength) cpuUsageHistory.shift()
    }
    function updateDiskUsageHistory() {
        diskUsageHistory = [...diskUsageHistory, diskUsedPercentage]
        if (diskUsageHistory.length > historyLength) diskUsageHistory.shift()
    }
    function updateGpuUsageHistory() {
        gpuUsageHistory = [...gpuUsageHistory, gpuUsage]
        if (gpuUsageHistory.length > historyLength) gpuUsageHistory.shift()
    }
    function updateHistories() {
        updateMemoryUsageHistory()
        updateSwapUsageHistory()
        updateZramUsageHistory()
        updateCpuUsageHistory()
        updateDiskUsageHistory()
        updateGpuUsageHistory()
    }

    Timer {
        // Sample once per second: historyLength entries are meant to cover
        // historyLength seconds, and a 1 ms tick re-read proc files, spawned
        // helper processes and rebuilt every history array 1000x per second.
        interval: 1000
        running: root.consumers > 0
        repeat: true
        onTriggered: {
            fileMeminfo.reload()
            fileStat.reload()
            fileSwaps.reload()

            if (root.thermalPath.length > 0) {
                fileTemp.reload()
                const raw = parseFloat(fileTemp.text().trim())
                if (!isNaN(raw) && raw > 0) {
                    root.cpuTemp = raw > 200 ? Math.round(raw / 100) / 10 : raw
                }
            } else if (!findThermalPathProc.running) {
                tempProcFallback.running = false
                tempProcFallback.running = true
            }

            if (root.diskTick % 10 === 0) {
                diskProc.running = false
                diskProc.running = true
            }
            root.diskTick++

            if (!gpuProc.running) gpuProc.running = true

            const textMeminfo = fileMeminfo.text()
            const textSwaps = fileSwaps.text()
            memoryTotal = Number(textMeminfo.match(/MemTotal: *(\d+)/)?.[1] ?? 1)
            memoryFree  = Number(textMeminfo.match(/MemAvailable: *(\d+)/)?.[1] ?? 0)

            // zram devices are backed by RAM but reported by the kernel as swap.
            // Count them separately and subtract them so Swap means disk swap only.
            let zramTotalKb = 0
            let zramUsedKb = 0
            for (const swapLine of textSwaps.trim().split("\n").slice(1)) {
                const parts = swapLine.trim().split(/\s+/)
                if (parts.length < 4 || !parts[0].startsWith("/dev/zram")) continue
                zramTotalKb += Number(parts[2]) || 0
                zramUsedKb  += Number(parts[3]) || 0
            }
            zramTotal = zramTotalKb
            zramFree  = zramTotalKb - Math.min(zramTotalKb, zramUsedKb)

            const memSwapTotal = Number(textMeminfo.match(/SwapTotal: *(\d+)/)?.[1] ?? 0)
            const memSwapFree  = Number(textMeminfo.match(/SwapFree: *(\d+)/)?.[1] ?? 0)
            swapTotal = Math.max(0, memSwapTotal - zramTotal)
            const nonZramUsed = Math.max(0, (memSwapTotal - memSwapFree) - zramUsed)
            swapFree  = swapTotal - Math.min(swapTotal, nonZramUsed)

            const textStat = fileStat.text()
            const cpuLine  = textStat.match(/^cpu\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)/)
            if (cpuLine) {
                const stats = cpuLine.slice(1).map(Number)
                const total = stats.reduce((a, b) => a + b, 0)
                const idle  = stats[3]
                if (previousCpuStats) {
                    const totalDiff = total - previousCpuStats.total
                    const idleDiff  = idle  - previousCpuStats.idle
                    cpuUsage = totalDiff > 0 ? (1 - idleDiff / totalDiff) : 0
                }
                previousCpuStats = { total, idle }
            }

            root.updateHistories()
            interval = Config.options?.resources?.updateInterval ?? 3000
        }
    }

    FileView { id: fileMeminfo; path: "/proc/meminfo" }
    FileView { id: fileStat;    path: "/proc/stat" }
    FileView { id: fileSwaps;   path: "/proc/swaps" }

    Process {
        id: findCpuMaxFreqProc
        environment: ({ LANG: "C", LC_ALL: "C" })
        command: ["bash", "-c", "lscpu | grep 'CPU max MHz' | awk '{print $4}'"]
        running: true
        stdout: StdioCollector {
            id: outputCollector
            onStreamFinished: {
                root.maxAvailableCpuString = (parseFloat(outputCollector.text) / 1000).toFixed(0) + " GHz"
            }
        }
    }
}
