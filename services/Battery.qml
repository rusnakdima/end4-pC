pragma Singleton

import qs.services
import qs.modules.common
import Quickshell
import Quickshell.Services.UPower
import QtQuick
import Quickshell.Io

Singleton {
    id: root
    property bool available: UPower.displayDevice.isLaptopBattery
    property var chargeState: UPower.displayDevice.state
    property bool isCharging: chargeState == UPowerDeviceState.Charging

    // Pure state helpers, unit-tested in tst_battery_glitch_guard.qml.
    // UPower device refreshes can expose a transient 0%/Unknown reading
    // (visible in `upower -d` history at full charge and on resume), and
    // FullyCharged on AC is not "not charging": trusting either fired
    // "Critically low battery" and an immediate suspend at 100%.
    function readingIsValid(state, pct) {
        if (state === UPowerDeviceState.Unknown)
            return false;
        // 0% is genuine only for a battery UPower already calls Empty;
        // anything else at exactly 0 is a refresh glitch.
        return pct > 0 || state === UPowerDeviceState.Empty;
    }
    function stateIsDischarging(state) {
        return state === UPowerDeviceState.Discharging
            || state === UPowerDeviceState.PendingDischarge
            || state === UPowerDeviceState.Empty;
    }
    function stateIsPluggedIn(state) {
        return state === UPowerDeviceState.Charging
            || state === UPowerDeviceState.PendingCharge
            || state === UPowerDeviceState.FullyCharged;
    }

    readonly property bool readingValid: available && readingIsValid(chargeState, percentage)
    readonly property bool isDischarging: stateIsDischarging(chargeState)
    property bool isPluggedIn: stateIsPluggedIn(chargeState)
    property real percentage: UPower.displayDevice?.percentage ?? 1
    readonly property bool allowAutomaticSuspend: Config.options.battery.automaticSuspend
    readonly property bool soundEnabled: Config.options.sounds.battery

    property bool isLow: readingValid && (percentage <= Config.options.battery.low / 100)
    property bool isCritical: readingValid && (percentage <= Config.options.battery.critical / 100)
    property bool isSuspending: readingValid && (percentage <= Config.options.battery.suspend / 100)
    property bool isFull: readingValid && (percentage >= Config.options.battery.full / 100)

    // "NotCharging" keeps its historical name for consumers; it now means
    // explicitly discharging on a trustworthy reading. FullyCharged on AC
    // and Unknown/0% refresh glitches never count as draining.
    property bool isLowAndNotCharging: isLow && isDischarging
    property bool isCriticalAndNotCharging: isCritical && isDischarging
    property bool isSuspendingAndNotCharging: allowAutomaticSuspend && isSuspending && isDischarging
    property bool isFullAndCharging: isFull && isCharging

    property real energyRate: UPower.displayDevice.changeRate
    property real timeToEmpty: UPower.displayDevice.timeToEmpty
    property real timeToFull: UPower.displayDevice.timeToFull

    // Keep the system-wide display device for power policy and the graph. The
    // settings details belong to a physical pack, not the combined reading.
    readonly property var device: UPower.devices.values.find(dev => dev.isLaptopBattery && dev.isPresent)
        ?? UPower.displayDevice
    readonly property real energy: device?.energy ?? 0
    readonly property real energyFull: device?.energyCapacity ?? device?.energyFull ?? 0
    readonly property real energyFullDesign: device?.energyFullDesign || packInfo.details.energyFullDesign || 0
    readonly property real voltage: device?.voltage || packInfo.details.voltage || 0
    readonly property real temperature: device?.temperature || packInfo.details.temperature || 0
    readonly property real capacity: energyFullDesign > 0 ? energyFull / energyFullDesign : health / 100
    readonly property int technology: device?.technology || packInfo.details.technology || 0
    readonly property string model: device?.model || packInfo.details.model || ""
    readonly property string serial: device?.serial || packInfo.details.serial || ""
    readonly property string vendor: device?.vendor || packInfo.details.vendor || ""
    readonly property bool isPresent: device?.isPresent ?? false
    readonly property bool online: device?.online ?? false
    readonly property int chargeCycles: device?.chargeCycles > 0 ? device.chargeCycles : (packInfo.details.chargeCycles ?? -1)

    // Quickshell exposes only part of UPower's device metadata. Linux provides
    // the missing fields together in one snapshot, without a helper process.
    function parseBatteryDetails(text) {
        const fields = {};
        for (const line of text.split("\n")) {
            const split = line.indexOf("=");
            if (split > 0) fields[line.slice(0, split)] = line.slice(split + 1).trim();
        }
        const technologies = { "Li-ion": 1, "Li-poly": 2, "LiFe": 3, "Pb": 4, "NiCd": 5, "NiMH": 6 };
        // Some packs report µAh instead of µWh. Use nominal µV, never the
        // fluctuating terminal voltage, to convert their design rating to Wh.
        return {
            energyFullDesign: fields.POWER_SUPPLY_ENERGY_FULL_DESIGN / 1e6
                || fields.POWER_SUPPLY_CHARGE_FULL_DESIGN * fields.POWER_SUPPLY_VOLTAGE_MIN_DESIGN / 1e12 || 0,
            voltage: fields.POWER_SUPPLY_VOLTAGE_NOW / 1e6 || 0,
            temperature: fields.POWER_SUPPLY_TEMP / 10 || 0,
            chargeCycles: Number(fields.POWER_SUPPLY_CYCLE_COUNT) > 0 ? Number(fields.POWER_SUPPLY_CYCLE_COUNT) : -1,
            technology: technologies[fields.POWER_SUPPLY_TECHNOLOGY] ?? 0,
            model: fields.POWER_SUPPLY_MODEL_NAME ?? "",
            serial: fields.POWER_SUPPLY_SERIAL_NUMBER ?? "",
            vendor: fields.POWER_SUPPLY_MANUFACTURER ?? ""
        };
    }

    FileView {
        id: packInfo
        property var details: ({})
        readonly property string name: root.device?.nativePath ?? ""
        path: root.device !== UPower.displayDevice && /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test(name)
            ? `/sys/class/power_supply/${name}/uevent` : ""
        printErrors: false
        onPathChanged: details = ({})
        onLoaded: details = root.parseBatteryDetails(text())
        onLoadFailed: details = ({})
    }

    // A small in-shell history so the Battery pane can show a usage/charge
    // graph like Android's battery screen. One sample per minute, capped at
    // 12 hours, reset when the shell restarts.
    property var history: []
    readonly property int historyLimit: 720

    function recordHistory() {
        if (!root.available) return;
        const next = root.history.slice();
        next.push({ t: Date.now(), p: root.percentage });
        while (next.length > root.historyLimit) next.shift();
        root.history = next;
    }

    function clearHistory() {
        root.history = [];
        root.recordHistory();
    }

    Component.onCompleted: recordHistory()

    Timer {
        interval: 60000
        repeat: true
        running: root.available
        onTriggered: {
            root.recordHistory();
            if (packInfo.path) packInfo.reload();
        }
    }

    property real health: (function() {
        const devList = UPower.devices.values;
        for (let i = 0; i < devList.length; ++i) {
            const dev = devList[i];
            if (dev.isLaptopBattery && dev.healthSupported) {
                const health = dev.healthPercentage;
                if (health === 0) {
                    return 0.01;
                } else if (health < 1) {
                    return health * 100;
                } else {
                    return health;
                }
            }
        }
        return 0;
    })()

    onIsLowAndNotChargingChanged: {
        if (!root.available || !isLowAndNotCharging) return;
        Quickshell.execDetached([
            "notify-send", 
            Translation.tr("Low battery"), 
            Translation.tr("Consider plugging in your device"), 
            "-u", "critical",
            "-a", "Shell",
            "--hint=int:transient:1",
        ])

        if (root.soundEnabled) Audio.playSystemSound("dialog-warning");
    }

    onIsCriticalAndNotChargingChanged: {
        if (!root.available || !isCriticalAndNotCharging) return;
        Quickshell.execDetached([
            "notify-send", 
            Translation.tr("Critically low battery"), 
            Translation.tr("Please charge!\nAutomatic suspend triggers at %1%").arg(Config.options.battery.suspend), 
            "-u", "critical",
            "-a", "Shell",
            "--hint=int:transient:1",
        ]);

        if (root.soundEnabled) Audio.playSystemSound("suspend-error");
    }

    // A genuine drain stays suspending; a refresh glitch clears within
    // seconds. Suspend only after 15 s continuous, and log the values
    // that caused it — the old instant path left no journal trace.
    Timer {
        id: suspendDebounceTimer
        interval: 15000
        repeat: false
        onTriggered: {
            if (!root.isSuspendingAndNotCharging) return;
            console.warn("[Battery] auto-suspend after sustained critical level: percentage="
                + (root.percentage * 100).toFixed(1) + "% state=" + root.chargeState
                + " pluggedIn=" + root.isPluggedIn);
            Quickshell.execDetached(["bash", "-c", `systemctl suspend || loginctl suspend`]);
        }
    }

    onIsSuspendingAndNotChargingChanged: {
        if (root.available && isSuspendingAndNotCharging)
            suspendDebounceTimer.restart();
        else
            suspendDebounceTimer.stop();
    }

    onIsFullAndChargingChanged: {
        if (!root.available || !isFullAndCharging) return;
        Quickshell.execDetached([
            "notify-send",
            Translation.tr("Battery full"),
            Translation.tr("Please unplug the charger"),
            "-a", "Shell",
            "--hint=int:transient:1",
        ]);

        if (root.soundEnabled) Audio.playSystemSound("complete");
    }

    onIsPluggedInChanged: {
        if (!root.available || !root.soundEnabled) return;
        if (isPluggedIn) {
            Audio.playSystemSound("power-plug")
        } else {
            Audio.playSystemSound("power-unplug")
        }
    }
}
