pragma Singleton
pragma ComponentBehavior: Bound

// From https://github.com/caelestia-dots/shell with modifications.
// License: GPLv3

import qs.modules.common
import qs.modules.common.functions
import qs.services
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick

/**
 * For managing brightness of monitors. Supports both brightnessctl and ddcutil.
 */
Singleton {
    id: root
    signal brightnessChanged(string screenName)

    // Shared value-scroll step, in percent. Gamma and keyboard backlight are
    // expressed in 0-100, monitor brightness in 0-1.
    readonly property real valueScrollStepPercent: Config.options.interactions.valueScrollStep
    readonly property real valueScrollStepFraction: valueScrollStepPercent / 100

    property var ddcMonitors: []
    readonly property list<BrightnessMonitor> monitors: Quickshell.screens.map(screen => monitorComp.createObject(root, {
        screen
    }))

    function getMonitorForScreen(screen: ShellScreen): var {
        return monitors.find(m => m.screen === screen);
    }

    // --- Pure helpers (unit-tested in tst_brightness_hardening.qml) ---

    // Software dim opacity for a level: hardware backlights clamp the
    // zero step to ~1%, so the dim layer floors at 99% opaque (1% of
    // the image stays visible) instead of the old brighter 5% floor.
    function softwareDimOpacityFor(level: real): real {
        const clamped = Math.max(0, Math.min(1, level));
        return (1 - clamped) * 0.99;
    }

    // Stable identity for a persisted software level: EDID serial when
    // the monitor reports a usable one, connector name otherwise (which
    // is also the legacy key, so old saved levels still match).
    function softwareStateKeyFor(screenObj): string {
        const serial = String(screenObj?.serialNumber ?? "").trim();
        const model = String(screenObj?.model ?? "").trim();
        if (serial !== "" && serial !== "0" && model !== "")
            return model + "|" + serial;
        return String(screenObj?.name ?? "");
    }

    // One `ddcutil detect --brief` block -> {name, busNum}, or null.
    // Blocks ddcutil did not validate ("Invalid display") are not
    // evidence of a working DDC channel and are rejected.
    function parseDdcDetectBlock(block: string): var {
        if (!block.startsWith("Display "))
            return null;
        const lines = block.split("\n").map(l => l.trim());
        const connector = lines.find(l => l.startsWith("DRM connector:"));
        const bus = lines.find(l => l.startsWith("I2C bus:"));
        if (!connector || !bus)
            return null;
        const name = connector.split("-").slice(1).join("-").trim();
        const busNum = (bus.split("/dev/i2c-")[1] ?? "").trim();
        if (!name || !busNum)
            return null;
        return { name, busNum };
    }

    // Internal panels expose an AUX channel in ddcutil's list, but that
    // is not an I2C monitor channel and internal backlights are sysfs.
    function isInternalConnector(name: string): bool {
        return name.startsWith("eDP-") || name.startsWith("LVDS-") || name.startsWith("DSI-");
    }

    function ddcMatchFor(screenName: string, usedBusNums: var): var {
        if (isInternalConnector(screenName))
            return null;
        return ddcMonitors.find(m => m.name === screenName && !usedBusNums.includes(m.busNum)) ?? null;
    }

    // User-visible backend tag for a screen: the monitor's own DDC/CI,
    // the kernel sysfs backlight, or the software simulation.
    function backendLabelFor(screen: ShellScreen): string {
        const monitor = getMonitorForScreen(screen);
        if (!monitor || !monitor.ready)
            return "";
        if (monitor.isSoftware)
            return Translation.tr("Software");
        if (monitor.isDdc)
            return Translation.tr("DDC");
        return Translation.tr("Backlight");
    }

    // Brightness only drives the monitor's own level: the hardware backlight/
    // DDC/CI control, or the software dim layer for screens without one.
    // Gamma is an independent control (NightLight dialog); brightness steps
    // never touch it, so they cannot drive the screen to full black via the
    // gamma floor.
    function increaseBrightness(screen): void {
        const monitor = getMonitorForScreen(screen ?? WM.focusedScreen);
        if (monitor)
            monitor.setBrightness(monitor.brightness + root.valueScrollStepFraction);
    }

    function decreaseBrightness(screen): void {
        const monitor = getMonitorForScreen(screen ?? WM.focusedScreen);
        if (monitor)
            monitor.setBrightness(monitor.brightness - root.valueScrollStepFraction);
    }

    function increaseKeyboardBrightness(): void {
        // Delegates to the monitor: the old brightnessctl call was broken here
        // twice over (a wrapper that forces -d amdgpu_bl1, and no such class).
        kbMonitor.increase();
    }

    function decreaseKeyboardBrightness(): void {
        kbMonitor.decrease();
    }
    reloadableId: "brightness"

    // connector -> sysfs backlight device name. Lets each screen's internal
    // backlight be addressed with `brightnessctl -d` instead of one global
    // write that changes every backlight at once.
    property var backlightDevices: ({})
    property bool backlightDevicesReady: false
    property bool ddcDetectDone: false

    onMonitorsChanged: {
        ddcMonitors = [];
        root.backlightDevices = ({});
        root.backlightDevicesReady = false;
        root.ddcDetectDone = false;
        ddcProc.running = true;
        backlightDeviceProc.running = true;
        detectionWatchdog.restart();
    }

    // Each monitor initializes as soon as the detection IT needs is
    // done (sysfs map always; DDC list only when no sysfs device
    // matched), instead of waiting for every detection and then
    // probing screens one after another.
    function maybeInitializeAll(): void {
        for (const monitor of monitors)
            monitor.maybeInitialize();
    }

    function ddcDetectFinished(): void {
        root.ddcDetectDone = true;
        root.maybeInitializeAll();
    }

    // A hung or missing detection binary must not leave every screen
    // permanently unready: after 10 s, proceed with whatever arrived.
    Timer {
        id: detectionWatchdog
        interval: 10000
        repeat: false
        onTriggered: {
            if (!root.ddcDetectDone) {
                console.warn("[Brightness] ddcutil detect timed out; proceeding without DDC data");
                root.ddcDetectDone = true;
            }
            if (!root.backlightDevicesReady) {
                console.warn("[Brightness] backlight device scan timed out; proceeding without sysfs data");
                root.backlightDevicesReady = true;
            }
            root.maybeInitializeAll();
        }
    }

    Process {
        id: backlightDeviceProc

        command: ["python3", Quickshell.shellPath("scripts/brightness/backlight_devices.py")]
        stdout: SplitParser {
            onRead: data => {
                const fields = data.trim().split(" ");
                if (fields.length === 2) root.backlightDevices[fields[0]] = fields[1];
            }
        }
        onExited: {
            root.backlightDevicesReady = true;
            root.maybeInitializeAll();
        }
    }

    Process {
        id: ddcProc

        command: ["ddcutil", "detect", "--brief"]
        stdout: SplitParser {
            splitMarker: "\n\n"
            onRead: data => {
                const parsed = root.parseDdcDetectBlock(data);
                if (parsed)
                    root.ddcMonitors.push(parsed);
            }
        }
        onExited: root.ddcDetectFinished()
    }

    component BrightnessMonitor: QtObject {
        id: monitor

        required property ShellScreen screen
        property bool isDdc
        // Neither DDC/CI nor a sysfs backlight: the screen is dimmed by a
        // click-through black layer. Any screen with neither DDC/CI nor a
        // sysfs backlight gets this backend by capability, never by name;
        // the old global brightnessctl fallback wrongly wrote the laptop panel.
        property bool isSoftware: false
        property string busNum
        property string backlightDevice: ""
        property int rawMaxBrightness: 100
        property real brightness
        property real brightnessMultiplier: 1.0
        property real multipliedBrightness: Math.max(0, Math.min(1, brightness * (Config.options.light.antiFlashbang.enable ? brightnessMultiplier : 1)))
        // Mirrors the hardware zero step: at level 0 the dim layer is
        // 99% opaque, leaving the same ~1% visible image a real
        // backlight's minimum step leaves.
        readonly property real softwareDimOpacity: root.softwareDimOpacityFor(monitor.multipliedBrightness)
        property bool ready: false
        property bool animateChanges: !monitor.isDdc
        // While end4pc-vnc hides this panel at the hardware level, the
        // backlight readback must not adopt the temporary zero or write it
        // back after the controller restores the saved level.
        readonly property bool hiddenForVnc: Vnc.screenHidden
            && Vnc.hideMode === "black"
            && ((Vnc.hideOutputs ?? []).includes(monitor.screen.name)
                || Vnc.hideOutput === monitor.screen.name)
        property bool adoptingHardwareRead: false

        onHiddenForVncChanged: {
            if (!monitor.hiddenForVnc && monitor.ready && !monitor.isSoftware)
                postVncReadTimer.restart();
        }

        readonly property Timer postVncReadTimer: Timer {
            interval: 250
            repeat: false
            onTriggered: monitor.readHardware()
        }

        onBrightnessChanged: {
            if (!monitor.ready) return;
            if (monitor.isSoftware) saveTimer.restart();
            root.brightnessChanged(screen.name);
        }

        // Software dimming has no hardware to remember its level, so keep
        // the last value in the shell's state file. Hardware panels retain
        // their own brightness across shell reloads already.
        function savedSoftwareLevel(): real {
            const entries = Persistent.states?.brightness?.software ?? [];
            const key = root.softwareStateKeyFor(monitor.screen);
            // EDID key first, legacy connector-name key as fallback so
            // levels saved before EDID keying still match.
            const entry = entries.find(e => e.name === key)
                ?? entries.find(e => e.name === monitor.screen.name);
            if (!entry) return 1.0;
            return Math.max(0, Math.min(1, Number(entry.value)));
        }

        function saveSoftwareLevel(): void {
            if (!monitor.isSoftware) return;
            const key = root.softwareStateKeyFor(monitor.screen);
            const entries = (Persistent.states?.brightness?.software ?? [])
                .filter(e => e.name !== key && e.name !== monitor.screen.name);
            entries.push({ name: key, value: monitor.brightness });
            Persistent.states.brightness.software = entries;
        }

        Behavior on multipliedBrightness {
            // Do not animate from the default 0 when the backend is still
            // initializing after a reload -- that briefly paints full black.
            enabled: monitor.ready && monitor.animateChanges
            NumberAnimation {
                duration: 200
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
        }
        onMultipliedBrightnessChanged: {
            if (monitor.animateChanges) syncBrightness();
            else setTimer.restart();
        }

        property bool initStarted: false
        property string probeStage: ""
        property int probeGen: 0
        property int activeProbeGen: -1
        property int ddcAttempts: 0
        property var lastProbeCommand: []
        property int writeFailures: 0

        // Precedence mirrors the hardware: an exact sysfs backlight
        // (internal panel) is built-in tech and wins; DDC/CI next; the
        // software layer only when neither answers a probe.
        function maybeInitialize(): void {
            if (monitor.ready || monitor.initStarted) return;
            if (!root.backlightDevicesReady) return;
            const sysfsDevice = root.backlightDevices[monitor.screen.name] ?? "";
            if (sysfsDevice) {
                monitor.startSysfsProbe(sysfsDevice);
                return;
            }
            if (!root.ddcDetectDone) return;
            const usedBuses = root.monitors
                .slice(0, root.monitors.indexOf(monitor))
                .map(m => m.busNum)
                .filter(b => b);
            const match = root.ddcMatchFor(monitor.screen.name, usedBuses);
            if (match)
                monitor.startDdcProbe(match.busNum);
            else
                monitor.enterSoftware(false);
        }

        function startDdcProbe(bus: string): void {
            monitor.initStarted = true;
            monitor.probeStage = "ddc";
            monitor.isDdc = true;
            monitor.isSoftware = false;
            monitor.busNum = bus;
            monitor.backlightDevice = "";
            monitor.ddcAttempts = 0;
            monitor.lastProbeCommand = ["ddcutil", "-b", bus, "getvcp", "10", "--brief"];
            monitor.beginProbe();
        }

        function startSysfsProbe(device: string): void {
            monitor.initStarted = true;
            monitor.probeStage = "sysfs";
            monitor.isDdc = false;
            monitor.isSoftware = false;
            monitor.busNum = "";
            monitor.backlightDevice = device;
            monitor.lastProbeCommand = ["sh", "-c",
                `echo "a b c $(/usr/bin/brightnessctl -d ${device} g) $(/usr/bin/brightnessctl -d ${device} m)"`];
            monitor.beginProbe();
        }

        function beginProbe(): void {
            monitor.probeGen += 1;
            monitor.activeProbeGen = monitor.probeGen;
            initProc.command = monitor.lastProbeCommand;
            initProc.running = true;
            probeTimer.restart();
        }

        function enterSoftware(keepBrightness: bool): void {
            monitor.initStarted = true;
            monitor.probeStage = "software";
            monitor.isDdc = false;
            monitor.isSoftware = true;
            monitor.busNum = "";
            monitor.backlightDevice = "";
            monitor.rawMaxBrightness = 100;
            monitor.animateChanges = true;
            if (!keepBrightness)
                monitor.brightness = monitor.savedSoftwareLevel();
            monitor.ready = true;
            probeTimer.stop();
            if (keepBrightness)
                monitor.saveTimer.restart();
        }

        // A failed probe must not leave a screen with no control at
        // all: DDC failure falls through to sysfs, then to software.
        function probeFailed(): void {
            if (monitor.probeStage === "ddc") {
                const device = root.backlightDevices[monitor.screen.name] ?? "";
                if (device) {
                    monitor.startSysfsProbe(device);
                    return;
                }
            }
            monitor.enterSoftware(false);
        }

        function downgradeToSoftware(reason: string): void {
            if (monitor.isSoftware) return;
            console.warn("[Brightness] " + monitor.screen.name + ": " + reason
                + "; switching to the software dim layer at the current level");
            monitor.enterSoftware(true);
        }

        // Bounded probe: a monitor that never answers must not block
        // this screen (or, via the old serial chain, every other one).
        readonly property Timer probeTimer: Timer {
            interval: 8000
            repeat: false
            onTriggered: {
                monitor.probeGen += 1;
                monitor.activeProbeGen = -1;
                initProc.running = false;
                console.warn("[Brightness] " + monitor.screen.name + ": probe timed out");
                monitor.probeFailed();
            }
        }

        readonly property Timer probeRetryTimer: Timer {
            interval: 1200
            repeat: false
            onTriggered: monitor.beginProbe()
        }

        function parseProbeOutput(data: string): var {
            const parts = data.trim().split(/\s+/);
            const current = parseInt(parts[3]);
            const max = parseInt(parts[4]);
            if (!Number.isFinite(current) || !Number.isFinite(max) || max <= 0)
                return null;
            return { current, max };
        }

        readonly property Process initProc: Process {
            stdout: SplitParser {
                onRead: data => {
                    const parsed = monitor.parseProbeOutput(data);
                    if (!parsed) return;
                    monitor.rawMaxBrightness = parsed.max;
                    monitor.brightness = parsed.current / parsed.max;
                    monitor.ready = true;
                }
            }
            onExited: (exitCode, exitStatus) => {
                if (monitor.activeProbeGen !== monitor.probeGen) return;
                monitor.activeProbeGen = -1;
                monitor.probeTimer.stop();
                if (monitor.ready) return;
                // Flaky DDC buses (portable monitors) get one bounded
                // retry before the screen is declared software-only.
                if (monitor.probeStage === "ddc" && monitor.ddcAttempts < 1) {
                    monitor.ddcAttempts += 1;
                    monitor.probeRetryTimer.restart();
                    return;
                }
                monitor.probeFailed();
            }
        }

        // One process per screen: a shared Process would let a second
        // monitor's write cancel the first one mid-exec. Writes that
        // keep failing mean the hardware channel is not really there:
        // log it and downgrade to the simulation instead of letting
        // the UI diverge from the screen forever.
        readonly property Process writeProc: Process {
            onExited: (exitCode, exitStatus) => {
                if (monitor.isSoftware) return;
                if (exitCode === 0) {
                    monitor.writeFailures = 0;
                    return;
                }
                monitor.writeFailures += 1;
                console.warn("[Brightness] " + monitor.screen.name + ": brightness write failed ("
                    + monitor.writeFailures + "/3), exit=" + exitCode + " status=" + exitStatus);
                if (monitor.writeFailures >= 3)
                    monitor.downgradeToSoftware("hardware writes keep failing");
            }
        }

        // We need a delay for DDC monitors because they can be quite slow and might act weird with rapid changes
        property var setTimer: Timer {
            id: setTimer
            interval: monitor.isDdc ? 300 : 0
            onTriggered: {
                syncBrightness();
            }
        }

        function syncBrightness() {
            if (monitor.isSoftware) return; // the overlay follows multipliedBrightness
            if (monitor.hiddenForVnc || monitor.adoptingHardwareRead) return;
            const brightnessValue = Math.max(monitor.multipliedBrightness, 0);
            if (monitor.isDdc) {
                const rawValueRounded = Math.max(Math.floor(brightnessValue * monitor.rawMaxBrightness), 1);
                writeProc.exec(["ddcutil", "-b", monitor.busNum, "setvcp", "10", rawValueRounded]);
            } else {
                if (!monitor.backlightDevice) return;
                // Raw steps, not integer percents: a 65535-step panel
                // keeps its resolution on slider drags. The 1% floor
                // preserves the never-fully-black minimum step.
                const floorRaw = Math.max(1, Math.round(monitor.rawMaxBrightness * 0.01));
                const rawValue = Math.max(floorRaw, Math.round(brightnessValue * monitor.rawMaxBrightness));
                writeProc.exec(["/usr/bin/brightnessctl", "-d", monitor.backlightDevice, "s", String(rawValue), "--quiet"])
            }
        }

        // Hardware can change behind our back (monitor OSD, EC keys,
        // other tools, resume restore). Re-read periodically and adopt
        // the level; failed reads (flaky DDC) are ignored, not acted on.
        function readHardware(): void {
            if (!monitor.ready || monitor.isSoftware || monitor.hiddenForVnc) return;
            if (readProc.running || monitor.setTimer.running) return;
            readProc.command = monitor.isDdc
                ? ["ddcutil", "-b", monitor.busNum, "getvcp", "10", "--brief"]
                : ["sh", "-c", `echo "a b c $(/usr/bin/brightnessctl -d ${monitor.backlightDevice} g) $(/usr/bin/brightnessctl -d ${monitor.backlightDevice} m)"`];
            readProc.running = true;
        }

        readonly property Timer readbackTimer: Timer {
            id: readbackTimer
            interval: monitor.isDdc ? 120000 : 30000
            repeat: true
            running: monitor.ready && !monitor.isSoftware && !monitor.hiddenForVnc
            onTriggered: monitor.readHardware()
        }

        readonly property Process readProc: Process {
            stdout: SplitParser {
                onRead: data => {
                    if (!monitor.ready || monitor.isSoftware) return;
                    const parsed = monitor.parseProbeOutput(data);
                    if (!parsed) return;
                    monitor.adoptingHardwareRead = true;
                    monitor.rawMaxBrightness = parsed.max;
                    monitor.brightness = parsed.current / parsed.max;
                    monitor.adoptingHardwareRead = false;
                }
            }
        }

        function setBrightness(value: real): void {
            value = Math.max(0, Math.min(1, value));
            monitor.brightness = value;
        }

        function setBrightnessMultiplier(value: real): void {
            monitor.brightnessMultiplier = value;
        }

        readonly property Timer saveTimer: Timer {
            interval: 250
            onTriggered: monitor.saveSoftwareLevel()
        }

        // Persistent loads asynchronously; if the saved software level was
        // not available during initialize(), apply it as soon as it is.
        readonly property Connections persistentReady: Connections {
            target: Persistent
            function onReadyChanged() {
                if (Persistent.ready && monitor.isSoftware && monitor.ready)
                    monitor.brightness = monitor.savedSoftwareLevel();
            }
        }
    }
    component KeyboardBrightnessMonitor: QtObject {
        id: kbMonitor

        // 0..100 percent. Both existing callers already speak it: the sidebar
        // slider divides brightnessPercent by 100, and the settings spin passes
        // the value straight back into set().
        property real brightness: 100
        readonly property real brightnessPercent: Math.round(brightness)

        // What the user asked for. Kept apart from `color` below so that the
        // snapped value the hardware reports can be shown without being fed
        // back into the next write as if it had been chosen.
        property string requestedColor: "#ffffff"

        // What the hardware is actually showing, snapped to the ten levels per
        // channel the panel has. A string rather than a color so it round-trips
        // into the page's string field as #RRGGBB instead of Qt's #AARRGGBB.
        property string color: "#ffffff"
        property var levels: [0, 0, 0]
        property bool rainbow: false
        // The EC backend exposes the panel's firmware rainbow bit. The kernel
        // LED driver only exposes a static RGB colour, so the switch is hidden
        // rather than pretending it works.
        property bool rainbowSupported: true
        property bool off: false
        property string backend: ""
        property bool available: false
        readonly property bool hasColor: available

        // Result of the last apply, rendered by the Keyboard page so a failure
        // is visible instead of silently doing nothing.
        property bool statusOk: true
        property string statusMessage: ""

        // The combination last handed to the hardware, so a repeated wallpaper
        // colour or a re-opened page does not hammer the EC.
        property string appliedKey: ""
        property string pendingKey: ""
        // True while a write is in flight: a probe that lands mid-drag must not
        // yank the slider back to the value the hardware already had.
        property bool applying: false
        // Whether the stored choice has been pushed once the config was ready.
        property bool configApplied: false

        readonly property string helper: "/usr/local/bin/kbd-rgb"

        function increase(): void { kbMonitor.set(kbMonitor.brightnessPercent + root.valueScrollStepPercent); }
        function decrease(): void { kbMonitor.set(kbMonitor.brightnessPercent - root.valueScrollStepPercent); }

        function report(ok: bool, message: string): void {
            kbMonitor.statusOk = ok;
            kbMonitor.statusMessage = message;
        }

        function clampPercent(p: real): int {
            return Math.max(0, Math.min(100, Math.round(p)));
        }

        // percent is 0..100, the shape SettingsQuickControls and the sidebar
        // slider already speak.
        function set(percent: int): void {
            if (!kbMonitor.available) {
                kbMonitor.report(false, Translation.tr("No keyboard backlight device"));
                return;
            }
            kbMonitor.brightness = kbMonitor.clampPercent(percent);
            kbMonitor.off = false;
            kbMonitor.schedule();
        }

        function setColor(r: int, g: int, b: int): void {
            kbMonitor.setColorHex(kbMonitor.toHex(r, g, b));
        }

        // Qt.color() in this Qt build hands back an object that carries r/g/b/a
        // and toString() but *no* isValid, *no* name() and *no* h/s/v -- so the
        // old `if (!c.isValid)` rejected every colour and `c.name()` threw.
        // Parsing is done with a regular expression instead; #rgb and #aarrggbb
        // are accepted and folded onto #rrggbb. Returns "" for anything else.
        function normalizeHex(value): string {
            let s = String(value === undefined || value === null ? "" : value).trim().toLowerCase();
            if (s.charAt(0) === "#") s = s.slice(1);
            if (/^[0-9a-f]{3}$/.test(s))
                s = s.charAt(0) + s.charAt(0) + s.charAt(1) + s.charAt(1) + s.charAt(2) + s.charAt(2);
            else if (/^[0-9a-f]{8}$/.test(s)) s = s.slice(2); // #aarrggbb -> rrggbb
            if (!/^[0-9a-f]{6}$/.test(s)) return "";
            return "#" + s;
        }

        function setColorHex(hex: string): void {
            if (!kbMonitor.available) {
                kbMonitor.report(false, Translation.tr("No keyboard backlight device"));
                return;
            }
            const normalized = kbMonitor.normalizeHex(hex);
            if (normalized === "") {
                kbMonitor.report(false, Translation.tr("Not a valid colour: ") + hex);
                return;
            }
            kbMonitor.requestedColor = normalized;
            kbMonitor.color = normalized;
            kbMonitor.off = false;
            kbMonitor.schedule();
        }

        // What the wallpaper-follow option feeds it: Appearance.colPrimary is
        // already derived from the wallpaper, so there is nothing to sample.
        // Invalid input is dropped silently -- a wallpaper change must never
        // paint an error into the page.
        function applyColor(colour): void {
            const normalized = kbMonitor.normalizeHex(colour);
            if (normalized === "") return;
            kbMonitor.requestedColor = normalized;
            kbMonitor.color = normalized;
            kbMonitor.off = false;
            kbMonitor.schedule();
        }

        function setMode(mode: string): void {
            if (!kbMonitor.available) return;
            if (mode === "rainbow" && !kbMonitor.rainbowSupported) {
                kbMonitor.report(false, Translation.tr("Rainbow cycling is not available with this keyboard driver"));
                return;
            }
            kbMonitor.rainbow = mode === "rainbow";
            kbMonitor.off = false;
            kbMonitor.schedule();
        }

        // The panel has no true off, so "Off" is the pure black colour, which
        // the helper maps onto the darkest state it can hold.
        function switchOff(): void {
            kbMonitor.setColorHex("#000000");
        }

        // The configured Appearance.colors role. Every one of these is a
        // property of the same object MaterialThemeLoader rewrites, so choosing
        // among them changes which colour is followed, never which mechanism.
        function roleColour() {
            switch (Config.options.light.keyboardColor.role) {
            case "primaryActive": return Appearance.colors.colPrimaryActive;
            case "secondary":      return Appearance.colors.colSecondary;
            case "tertiary":       return Appearance.colors.colTertiary;
            default:               return Appearance.colors.colPrimary;
            }
        }

        // One gate for every role watcher: colour management has to be on and
        // the keyboard has to be following the wallpaper.
        function restartFollow(): void {
            if (!Config.options.light.keyboardColor.followWallpaper) return;
            followTimer.restart();
        }

        // A Material colour is chosen to read on a surface, where a lightly
        // saturated tone looks calm and correct; laid on a keyboard it reads as
        // white-lit and washed out. The theme's *hue* and *lightness* are kept
        // exactly -- same role, same signal, same mechanism -- and only
        // saturation is taken to full, which is what the palette's lower rows
        // show. This is applied only to the followed colour: a colour picked by
        // hand from the palette is sent as chosen.
        function hardwareColour(value): string {
            const c = Qt.color(value);
            const r = c.r, g = c.g, b = c.b;
            const mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn;
            if (mx <= 0) return "#000000";
            let h = 0;
            if (d > 0) {
                if (mx === r) h = ((g - b) / d + 6) % 6;
                else if (mx === g) h = (b - r) / d + 2;
                else h = (r - g) / d + 4;
                h *= 60;
            }
            // HSV, full saturation, same value as the theme picked.
            const out = Qt.hsva(h / 360, 1, mx, 1);
            const two = x => Math.round(Math.max(0, Math.min(1, x)) * 255)
                .toString(16).padStart(2, "0");
            return "#" + two(out.r) + two(out.g) + two(out.b);
        }

        // The exact colour "match the wallpaper" sends: the configured role,
        // then rendered for the keyboard.
        function followColour(): string {
            return kbMonitor.hardwareColour(kbMonitor.roleColour());
        }

        function applyFromConfig(): void {
            if (!kbMonitor.available) return;
            kbMonitor.configApplied = true;
            if (Config.options.light.keyboardColor.followWallpaper) {
                kbMonitor.applyColor(kbMonitor.followColour());
                return;
            }
            const stored = Config.options.light.keyboardColor.color;
            if (stored && stored !== "")
                kbMonitor.setColorHex(stored);
        }

        function toHex(r: int, g: int, b: int): string {
            return "#" + [r, g, b]
                .map(v => Math.max(0, Math.min(255, v)).toString(16).padStart(2, "0"))
                .join("");
        }

        // Coalesce: a hue drag and matugen both emit bursts, and every write
        // costs a sudo spawn plus an EC transaction.
        function schedule(): void {
            applyTimer.restart();
        }

        function buildKey(): string {
            // Only what the helper is actually asked for. `off` is display state
            // read back from probe; it never keys an apply, so a dark colour
            // cannot turn the next apply into a different command.
            return [
                kbMonitor.requestedColor,
                kbMonitor.brightnessPercent,
                kbMonitor.rainbow ? "rainbow" : "static"
            ].join("|");
        }

        function doApply(): void {
            if (!kbMonitor.available) {
                kbMonitor.report(false, Translation.tr("No keyboard backlight device"));
                return;
            }
            // exec() stops whatever is already running, so firing it mid-flight
            // would kill an in-process write and have its signal-driven exit
            // reported as a failure ("check sudo access"). Wait for it instead;
            // the timer keeps coming back until the state matches.
            if (applyProc.running) {
                applyTimer.restart();
                return;
            }
            const key = kbMonitor.buildKey();
            if (key === kbMonitor.appliedKey) return;
            kbMonitor.pendingKey = key;
            kbMonitor.applying = true;
            // Arguments go in as an array, never through a shell: a malformed
            // colour cannot reach sh even if it slipped the validation above.
            applyProc.exec([
                "sudo", "-n", kbMonitor.helper, "set",
                "--color", kbMonitor.requestedColor,
                "--brightness", String(kbMonitor.brightnessPercent),
                "--mode", kbMonitor.rainbow ? "rainbow" : "static"
            ]);
        }

        function probe(): void {
            // exec() assigns its argument to `command`, so the whole argv must be
            // passed here: an empty list starts an empty command, which is why the
            // panel used to report "no device" even with a working helper.
            probeProc.exec(["sudo", "-n", kbMonitor.helper, "probe"]);
        }

        // Applies the state from a successful `set` reply instead of probing
        // for it again. The driving fields are only taken when no further apply
        // is queued, so a fast run of clicks cannot be undone by a reply that
        // describes an earlier one.
        function adoptApply(data): void {
            kbMonitor.available = true;
            if (typeof data.backend === "string") kbMonitor.backend = data.backend;
            if (typeof data.color === "string") kbMonitor.color = data.color;
            if (Array.isArray(data.levels)) kbMonitor.levels = data.levels;
            if (typeof data.off === "boolean") kbMonitor.off = data.off;
            if (typeof data.rainbowSupported === "boolean")
                kbMonitor.rainbowSupported = data.rainbowSupported;
            if (!applyTimer.running) {
                if (typeof data.mode === "string") kbMonitor.rainbow = data.mode === "rainbow";
                if (typeof data.brightness === "number")
                    kbMonitor.brightness = kbMonitor.clampPercent(data.brightness);
            }
        }

        function adoptProbe(data): void {
            kbMonitor.available = data.available !== false;
            if (!kbMonitor.available) return;
            kbMonitor.backend = typeof data.backend === "string" ? data.backend : "";
            if (typeof data.rainbowSupported === "boolean")
                kbMonitor.rainbowSupported = data.rainbowSupported;
            // The helper reports the closest colour it could display, which is
            // what the page must preview -- not the value that was requested.
            if (typeof data.color === "string") kbMonitor.color = data.color;
            if (Array.isArray(data.levels)) kbMonitor.levels = data.levels;
            kbMonitor.off = data.off === true;

            // A probe that lands while an apply is queued describes the state
            // from *before* that apply. Adopting it flips the control the user
            // just moved back to its old value, and the queued write then builds
            // the same key it already has -- so it never runs. That is exactly
            // what made the rainbow switch look dead, so the driving properties
            // are only taken from the hardware when nothing is in flight.
            const idle = !kbMonitor.applying && !applyTimer.running;
            if (idle) {
                kbMonitor.rainbow = data.rainbow === true;
                if (typeof data.brightness === "number")
                    kbMonitor.brightness = kbMonitor.clampPercent(data.brightness);
            }
            // The config may have been ready before the device was: this is the
            // first moment the stored colour can actually be pushed.
            if (Config.ready && !kbMonitor.configApplied) kbMonitor.applyFromConfig();
        }

        // QtObject has no default property, so every child is a property --
        // the same trick BrightnessMonitor uses for initProc.

        // One probe tells us the backend, the current colour and the stored
        // brightness; without a device the page says so instead of pretending.
        // The command is supplied by probe() below.
        readonly property Process probeProc: Process {
            stdout: StdioCollector { id: kbProbeOut }
            stderr: StdioCollector { id: kbProbeErr }
            onExited: (exitCode) => {
                if (exitCode !== 0) {
                    // sudo -n cannot prompt here, so the helper's own message
                    // (or sudo's) has to be shown verbatim.
                    const err = kbProbeErr.text.trim();
                    kbMonitor.available = false;
                    kbMonitor.report(false, err !== ""
                        ? err
                        : Translation.tr("Could not read the keyboard backlight."));
                    return;
                }
                const text = kbProbeOut.text.trim();
                if (text === "") return;
                let data;
                try {
                    data = JSON.parse(text);
                } catch (e) {
                    kbMonitor.report(false, Translation.tr("Unexpected reply from the keyboard helper."));
                    return;
                }
                kbMonitor.adoptProbe(data);
                if (data.available === false) {
                    kbMonitor.report(false, data.error || Translation.tr("No keyboard backlight device"));
                } else if (!kbMonitor.applying) {
                    kbMonitor.report(true, "");
                }
            }
        }

        readonly property Process applyProc: Process {
            stdout: StdioCollector { id: kbApplyOut }
            stderr: StdioCollector { id: kbApplyErr }
            onExited: (exitCode) => {
                kbMonitor.applying = false;
                if (exitCode === 0) {
                    kbMonitor.appliedKey = kbMonitor.pendingKey;
                    kbMonitor.report(true, "");
                    // The helper's reply already carries the resulting colour,
                    // levels, brightness and mode, so the old follow-up probe()
                    // -- a second sudo spawn plus a second EC read after every
                    // single write -- is dropped. Fall back to it only if the
                    // reply could not be read.
                    let data = null;
                    try {
                        data = JSON.parse(kbApplyOut.text.trim());
                    } catch (e) {
                        data = null;
                    }
                    if (data && data.ok === true) kbMonitor.adoptApply(data);
                    else kbMonitor.probe();
                    return;
                }
                // Prefer the JSON error the helper wrote; fall back to whatever
                // sudo itself printed when it refused without a password.
                let detail = kbApplyErr.text.trim();
                if (detail === "") {
                    try {
                        const data = JSON.parse(kbApplyOut.text.trim());
                        if (data && data.error) detail = data.error;
                    } catch (e) { /* nothing better to show */ }
                }
                kbMonitor.report(false, detail !== ""
                    ? detail
                    : Translation.tr("Could not set the keyboard colour. Check sudo access to /usr/local/bin/kbd-rgb."));
            }
        }

        // Singletons are created lazily (see MaterialThemeLoader), so a stored
        // colour has to be re-applied on each config revision, not on
        // construction -- otherwise a restart would leave the keyboard dark.
        readonly property Connections configReady: Connections {
            target: Config
            function onRevisionChanged() {
                if (Config.ready) kbMonitor.applyFromConfig();
            }
        }

        // matugen emits several colour changes for one wallpaper; coalesce them
        // (the same reason ColorSchemes delays its regenerations).
        readonly property Timer followTimer: Timer {
            interval: 300
            onTriggered: kbMonitor.applyFromConfig()
        }

        readonly property Timer applyTimer: Timer {
            interval: 80
            onTriggered: kbMonitor.doApply()
        }

        // The same mechanism every dynamic appearance element uses:
        // MaterialThemeLoader watches the generated theme file and rewrites
        // Appearance.colors, so this listens to the very signal the rest of the
        // shell already reacts to rather than sampling the wallpaper itself.
        readonly property Connections wallpaperColour: Connections {
            target: Appearance.colors
            function onColPrimaryChanged() { kbMonitor.restartFollow(); }
            function onColPrimaryActiveChanged() { kbMonitor.restartFollow(); }
            function onColSecondaryChanged() { kbMonitor.restartFollow(); }
            function onColTertiaryChanged() { kbMonitor.restartFollow(); }
        }


        Component.onCompleted: kbMonitor.probe()
    }

    // Exposed so the settings pages and the quick controls can read the level
    // and apply a colour. Nothing else in the shell owns this object.
    readonly property KeyboardBrightnessMonitor kbMonitor: KeyboardBrightnessMonitor {}

    // The named colours the settings UI offers, as hex: one table keeps the
    // Keyboard page swatches and the quick-control select from drifting apart.
    // These are the *requested* values; kbd-rgb snaps them to the ten levels
    // per channel the panel has, and the page previews the snapped result.
    readonly property var keyboardColors: [
        { value: "#ffffff", color: "#ffffff", displayName: Translation.tr("White") },
        { value: "#ff5252", color: "#ff5252", displayName: Translation.tr("Red") },
        { value: "#ff9800", color: "#ff9800", displayName: Translation.tr("Orange") },
        { value: "#ffd600", color: "#ffd600", displayName: Translation.tr("Yellow") },
        { value: "#4caf50", color: "#4caf50", displayName: Translation.tr("Green") },
        { value: "#26c6da", color: "#26c6da", displayName: Translation.tr("Cyan") },
        { value: "#42a5f5", color: "#42a5f5", displayName: Translation.tr("Blue") },
        { value: "#ab47bc", color: "#ab47bc", displayName: Translation.tr("Purple") },
        { value: "#ec407a", color: "#ec407a", displayName: Translation.tr("Magenta") },
        { value: "#000000", color: "#000000", displayName: Translation.tr("Off") }
    ]

    Component {
        id: monitorComp

        BrightnessMonitor {}
    }

    // Anti-flashbang
    property int workspaceAnimationDelay: 500
    property int contentSwitchDelay: 30
    property string screenshotDir: "/tmp/quickshell/brightness/antiflashbang"
    function brightnessMultiplierForLightness(x: real): real {
        // I hand picked some values and fitted an exponential curve for this
        // 6.600135 + 216.360356 * e^(-0.0811129189x)
        // Division by 100 is to normalize to [0, 1]
        return (6.600135 + 216.360356 * Math.pow(Math.E, -0.0811129189 * x)) / 100.0;
    }
    Variants {
        model: Quickshell.screens
        Scope {
            id: screenScope
            required property var modelData
            property string screenName: modelData.name
            property string screenshotPath: `${root.screenshotDir}/screenshot-${screenName}.png`
            Connections {
                enabled: Config.options.light.antiFlashbang.enable && Appearance.m3colors.darkmode
                target: Hyprland
                function onRawEvent(event) {
                    if (["activewindowv2", "windowtitlev2"].includes(event.name)) {
                        screenshotTimer.interval = root.contentSwitchDelay;
                        screenshotTimer.restart();
                    } else if (["workspacev2"].includes(event.name)) {
                        screenshotTimer.interval = root.workspaceAnimationDelay;
                        screenshotTimer.restart();
                    }
                }
            }

            Timer {
                id: screenshotTimer
                interval: 700 // This is what I have for a Hyprland ws anim
                onTriggered: {
                    screenshotProc.running = false;
                    screenshotProc.running = true;
                }
            }

            Process {
                id: screenshotProc
                command: ["bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(root.screenshotDir)}'`
                    + ` && grim -o '${StringUtils.shellSingleQuoteEscape(screenScope.screenName)}' -`
                    + ` | magick png:- -colorspace Gray -format "%[fx:mean*100]" info:`
                ]
                stdout: StdioCollector {
                    id: lightnessCollector
                    onStreamFinished: {
                        Quickshell.execDetached(["rm", screenScope.screenshotPath]); // Cleanup
                        const lightness = lightnessCollector.text
                        const newMultiplier = root.brightnessMultiplierForLightness(parseFloat(lightness))
                        Brightness.getMonitorForScreen(screenScope.modelData).setBrightnessMultiplier(newMultiplier)
                    }
                }
            }
        }
    }

    // Software brightness layer: one click-through black surface per screen
    // when the backend is software. Top layer keeps it over normal windows,
    // and the empty input mask lets every click reach the desktop.
    // Inherent simulation limits vs a real backlight: the layer is part
    // of the composited image (screenshots/screencast see the dim, the
    // cursor plane stays undimmed), it sits below the session lock and
    // greeter, and it saves no panel power. The level itself mimics
    // hardware steps: linear in the same 0..1 range, 1% visible floor.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: dimWindow
            required property var modelData
            readonly property var monitor: root.getMonitorForScreen(modelData)
            // A non-finite opacity (saved state missing or a failed probe)
            // must not turn the layer into an opaque black fullscreen block.
            // Software dimming is local-only; while a VNC client is
            // connected it would be baked into the captured frame and make
            // the remote desktop appear dark. Hide the layer during the
            // session and restore the saved level when it ends.
            readonly property real dimOpacity: (Vnc.clientConnected ?? false)
                ? 0
                : (Number.isFinite(monitor?.softwareDimOpacity ?? 0)
                    ? monitor.softwareDimOpacity
                    : 0)

            screen: modelData
            color: Qt.rgba(0, 0, 0, dimWindow.dimOpacity)
            visible: dimWindow.monitor?.ready === true && dimWindow.dimOpacity > 0.001
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Top
            // Deliberately outside the "quickshell:" namespace: dots-hyprland's
            // layer rules enable blur + xray + ignore_alpha 0.79 on
            // "quickshell:.*". Once this full-screen dim layer's alpha passes
            // 0.79 (brightness below ~20%) the blur turns on and xray samples
            // only the wallpaper, replacing every window behind it (the screen
            // content vanishes) with a blurred wallpaper.
            WlrLayershell.namespace: "end4:brightness-dim"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            mask: Region { item: null }
        }
    }

    // External trigger points

    IpcHandler {
        target: "brightness"

        function increment() {
            root.increaseBrightness()
        }

        function decrement() {
            root.decreaseBrightness()
        }

        // Per-screen backend + level, for diagnosis from a terminal:
        //   qs ipc call brightness status
        function status(): string {
            return JSON.stringify(root.monitors.map(m => ({
                screen: m.screen.name,
                ready: m.ready,
                backend: m.isSoftware ? "software" : (m.isDdc ? "ddc" : "sysfs"),
                device: m.isDdc ? m.busNum : m.backlightDevice,
                brightness: m.brightness
            })));
        }
    }

    CompositorGlobalShortcut {
        name: "brightnessIncrease"
        description: "Increase brightness"
        onPressed: root.increaseBrightness()
    }

    CompositorGlobalShortcut {
        name: "brightnessDecrease"
        description: "Decrease brightness"
        onPressed: root.decreaseBrightness()
    }
    CompositorGlobalShortcut {
        name: "keyboardBrightnessIncrease"
        description: "Increase keyboard brightness"
        onPressed: root.increaseKeyboardBrightness()
    }

    CompositorGlobalShortcut {
        name: "keyboardBrightnessDecrease"
        description: "Decrease keyboard brightness"
        onPressed: root.decreaseKeyboardBrightness()
    }
}
