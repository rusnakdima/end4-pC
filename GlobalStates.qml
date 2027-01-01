import qs.modules.common
import qs.services
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
pragma Singleton
pragma ComponentBehavior: Bound

Singleton {
    id: root
    signal requestBluetoothDialog()
    property bool advancedPasteOpen: false
    property bool imagePreviewOpen: false
    property bool peekOpen: false
    property bool barOpen: true
    // True while the bar is hidden by its auto hide, so that everything the
    // bar draws below itself (the music line under the island pill) can go
    // away with it.
    property bool barHidden: false
    property bool barStyleEditorOpen: false
    property bool crosshairOpen: false
    property bool equalizerOpen: false
    property bool sidebarLeftOpen: false
    property bool sidebarRightOpen: false
    // The waffle family drives its own sidebars, so it never fights the
    // end4-pC sidebars for the same state.
    property bool waffleSidebarLeftOpen: false
    property bool waffleSidebarRightOpen: false
    property bool mediaControlsOpen: false
    property bool osdBrightnessOpen: false
    property bool settingsOpen: false
    property bool osdVolumeOpen: false
    // The OSD is requested by a specific screen when a mouse-wheel zone
    // fires; keyboard/IPC callers leave the name empty and use focus.
    property string osdScreenName: ""
    readonly property var osdScreen: {
        if (root.osdScreenName !== "") {
            const found = Quickshell.screens.find(screen => screen.name === root.osdScreenName);
            if (found) return found;
        }
        return WM.focusedScreen;
    }
    // Wheel zones can adjust a non-default device; the volume indicator uses
    // these overrides instead of the default sink while the OSD is open.
    property real osdVolumeOverride: -1
    property bool osdVolumeMutedOverride: false
    property string osdVolumeDeviceName: ""
    property bool oskOpen: false
    property bool overlayOpen: false
    property bool overviewOpen: false
    property bool windowSwitcherOpen: false
    property bool regionSelectorOpen: false
    property bool screenshotEditorOpen: false
    property bool searchOpen: false
    property bool screenLocked: false
    property bool screenLockContainsCharacters: false
    property bool screenUnlockFailed: false
    property bool screenTranslatorOpen: false
    property bool sessionOpen: false
    property bool superDown: false
    property bool superReleaseMightTrigger: true
    property bool wallpaperSelectorOpen: false
    property bool workspaceShowNumbers: false
    property var settingsTarget: null
    // The dynamic 4th-level Settings pane: a Wi-Fi network or Bluetooth
    // device selected from its list. `kind` is "wifi" or "bluetooth".
    property var settingsDetail: null

    // The single filter shared by the consolidated keybind block on the
    // Keyboard page and by search navigation. Activating a keybind result
    // clears it before opening the page, so the row being highlighted is
    // never hidden by a filter typed earlier.
    property string keybindFilter: ""

    // True while the Keyboard page is listening for a combination. The
    // settings window arms a compositor shortcut inhibitor with this, so a
    // chord that is already bound (SUPER+I, the settings toggle) reaches the
    // window instead of closing it. `keybindCaptureInhibited` is the
    // inhibitor's own report: when it stays false the compositor is still
    // holding the chord and the page offers the typed fallback.
    property bool keybindCaptureArmed: false
    property bool keybindCaptureInhibited: false

    // The theme's own WlSessionLock is the lock screen. A Quickshell reload or
    // a full qs restart destroys its lock surface; Hyprland then paints its
    // "lock screen died" fallback. misc:allow_session_lock_restore is enabled,
    // so the reloaded shell can take the lock back, but it has to remember that
    // the session is locked. This marker lives in the runtime dir (tmpfs) and
    // records the Hyprland instance, so a reboot or a compositor restart does
    // not inherit a stale lock.
    property bool lockStateInitialized: false
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") ?? "/tmp"
    readonly property string lockStatePath: `${root.runtimeDir}/end4-pC-locked`
    // Set while Quickshell is reloading. Lives in tmpfs so a reboot clears it.
    readonly property string reloadMarkerPath: `${root.runtimeDir}/end4-pC-reloading`
    readonly property string lockStateSession: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? "1"

    function initLockState(): void {
        if (root.lockStateInitialized || !Config.ready) return
        root.lockStateInitialized = true
        // A reload marker cannot outlive the shell instance that wrote it.
        reloadMarkerFile.setText("")
        if (Config.options.lock.useHyprlock) return
        const saved = lockStateFile.text().trim()
        if (saved !== "" && saved === root.lockStateSession) root.screenLocked = true
    }
    function writeLockState(locked: bool): void {
        lockStateFile.setText(locked ? root.lockStateSession : " ")
    }

    // Generic helper: dismiss every panel. Not called by the OSD, which is a
    // purely visual overlay and must leave panels and focus alone.
    function closePanels(): void {
        root.advancedPasteOpen = false
        root.imagePreviewOpen = false
        root.peekOpen = false
        root.barStyleEditorOpen = false
        root.crosshairOpen = false
        root.equalizerOpen = false
        root.mediaControlsOpen = false
        root.settingsOpen = false
        root.oskOpen = false
        root.overlayOpen = false
        root.overviewOpen = false
        root.windowSwitcherOpen = false
        root.regionSelectorOpen = false
        root.searchOpen = false
        root.screenTranslatorOpen = false
        root.sessionOpen = false
        root.wallpaperSelectorOpen = false
    }
    FileView {
        id: lockStateFile
        path: root.lockStatePath
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        watchChanges: false
        printErrors: false
    }
    FileView {
        id: reloadMarkerFile
        path: root.reloadMarkerPath
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        watchChanges: false
        printErrors: false
    }
    Connections {
        target: Config
        function onReadyChanged(): void { root.initLockState() }
    }
    Component.onCompleted: root.initLockState()

    onScreenLockedChanged: {
        root.writeLockState(root.screenLocked)
    }

    // Reloads while locked are safe: the lock marker makes the reloaded shell
    // acquire the theme lock again. Do not defer them, or verification reloads
    // while locked would silently do nothing.
    function requestShellReload(): void {
        reloadMarkerFile.setText(root.lockStateSession)
        // A hard reload tears down the shell's BlueZ/PipeWire clients and can
        // drop a connected headset. Remember the connected devices so the
        // fresh engine can restore only the ones that did not come back.
        BluetoothRestore.snapshot()
        Quickshell.reload(true);
    }

    // Lock with the theme's own lock screen. hyprlock remains an opt-in
    // fallback (Settings > Use Hyprlock), but the theme lock is the default.
    function lock(): void {
        if (Config.options.lock.useHyprlock) {
            Quickshell.execDetached(["bash", "-c", "pidof hyprlock || hyprlock"]);
            return;
        }
        // Write before changing the state so an immediate reload cannot lose it.
        root.writeLockState(true)
        root.screenLocked = true
    }

    function openSettingsAt(pageId, label, section, subsection) {
        root.settingsOpen = true;
        Qt.callLater(() => {
            root.settingsTarget = { page: pageId, label: label ?? "", section: section ?? "", subsection: subsection ?? "" };
        });
    }

    // Open the dynamic 4th-level pane for one Wi-Fi network or Bluetooth
    // device, nested under Wi-Fi/Bluetooth in the Settings sidebar.
    function openSettingsDetail(kind, key, title, icon) {
        root.settingsDetail = { kind: kind, key: key, title: title, icon: icon ?? kind };
        root.openSettingsAt("network-detail", "", "", "");
    }
    property Item currentPageInstance: null
    property list<real> visualizerPoints: []
    property bool desktopWidgetKeyboardFocus: false
    property bool desktopMenuOpen: false
    property var desktopMenuScreen: null
    property real desktopMenuX: 0
    property real desktopMenuY: 0
    property string wallpaperSelectorTarget: "wallpaper"
    property bool dropShelfOpen: false
    property real dropShelfX: 0
    property real dropShelfY: 0
    property string osdIndicatorType: "volume"
    property bool barCenterOnly: false
    property int dashboardPage: 0
    property string dashboardGroup: ""
    property var frameHover: ({})
    function setFrameHover(screenName, side, hovered) {
        const key = `${screenName}:${side}`;
        if ((root.frameHover[key] ?? false) === hovered) return;
        const next = Object.assign({}, root.frameHover);
        next[key] = hovered;
        root.frameHover = next;
    }
    function isFrameHovered(screenName, side) {
        return root.frameHover[`${screenName}:${side}`] ?? false;
    }
    // Do not hide the top bar for a hardcoded 3s on startup; keep the
    // property so existing bindings stay valid.
    property bool startupLockPending: false


    signal centeredWallpaperThumpRequested()

    // Shared by desktop (Background) and lock screen (LockSurface) scroll-to-cycle
    readonly property var centeredShapeOptions: [
        "Circle", "Square", "Slanted", "Arch", "Arrow", "SemiCircle", "Oval", "Pill",
        "Triangle", "Diamond", "ClamShell", "Pentagon", "Gem", "Sunny", "VerySunny",
        "Cookie4Sided", "Cookie6Sided", "Cookie7Sided", "Cookie9Sided", "Cookie12Sided",
        "Ghostish", "Clover4Leaf", "Clover8Leaf", "Burst", "SoftBurst", "Flower",
        "Puffy", "PuffyDiamond", "PixelCircle", "Bun", "Heart"
    ]
    function cycleCenteredWallpaperShape(direction) {
        const opts = root.centeredShapeOptions
        const i = opts.indexOf(Config.options.background.centeredWallpaperShape)
        Config.options.background.centeredWallpaperShape = opts[(i + direction + opts.length) % opts.length]
    }

    readonly property var hotCornerOptions: [
        { displayName: Translation.tr("None"),                  value: "none" },
        { displayName: Translation.tr("Left Sidebar"),           value: "sidebarLeftOpen" },
        { displayName: Translation.tr("Right Sidebar"),          value: "sidebarRightOpen" },
        { displayName: Translation.tr("Overview Launcher"),               value: "overviewOpen" },
        { displayName: Translation.tr("Wallpaper Selector"),     value: "wallpaperSelectorOpen" },
        { displayName: Translation.tr("Media Controls"),         value: "mediaControlsOpen" },
        { displayName: Translation.tr("Overlay"),                value: "overlayOpen" },
        { displayName: Translation.tr("ScreenShot Region"),        value: "regionSelectorOpen" },
        { displayName: Translation.tr("Screen Translator"),      value: "screenTranslatorOpen" },
        { displayName: Translation.tr("On-screen Keyboard"),     value: "oskOpen" },
        { displayName: Translation.tr("Session Menu"),           value: "sessionOpen" },
        { displayName: Translation.tr("Equalizer"),           value: "equalizerOpen" }
    ]

    function toggleState(name) {
        if (!name || name === "none") return;
        root[name] = !root[name];
    }
    
    onSidebarRightOpenChanged: {
        if (GlobalStates.sidebarRightOpen) {
            Notifications.timeoutAll();
            Notifications.markAllRead();
        }
    }

    Timer {
        id: barRefreshTimer
        interval: 200
        repeat: false
        onTriggered: {
            root.barOpen = true
        }
    }

    function refreshBar() {
        if (!root.barOpen) return;
        root.barOpen = false
        barRefreshTimer.restart()
    }

    CompositorGlobalShortcut {
        name: "workspaceNumber"
        description: "Hold to show workspace numbers, release to show icons"
        onPressed: { root.superDown = true }
        onReleased: { root.superDown = false }
    }

    // The Hyprland key hook dispatches this on Super release. It does not rely
    // on GlobalShortcut.onReleased, which Hyprland's Lua release binds do not
    // deliver reliably on 0.57.
    CompositorGlobalShortcut {
        name: "workspaceNumberRelease"
        description: "Clears the Super-hold state"
        onPressed: { root.superDown = false }
    }

    IpcHandler {
        target: "background"
        function toggleCenteredWallpaper(): void {
            Config.options.background.centeredWallpaper = !Config.options.background.centeredWallpaper
        }
    }

    property int currentMonth: new Date().getMonth() + 1

    function seasonForMonth(month) {
        if (month === 12 || month === 1 || month === 2) return "winter"
        if (month >= 3 && month <= 5) return "spring"
        if (month >= 6 && month <= 8) return "summer"
        return "autumn"
    }

    readonly property string activeSeason: {
        const s = Persistent.states.winter.season || "auto"
        if (s === "winter" || s === "spring" || s === "summer" || s === "autumn")
            return s
        return root.seasonForMonth(root.currentMonth)
    }

    readonly property string seasonIcon: {
        if (root.activeSeason === "spring") return "local_florist"
        if (root.activeSeason === "summer") return "wb_sunny"
        if (root.activeSeason === "autumn") return "eco"
        return "ac_unit"
    }

    Timer {
        interval: 3600000
        running: true
        repeat: true
        onTriggered: root.currentMonth = new Date().getMonth() + 1
    }

    IpcHandler {
        target: "winter"
        function toggle(): void {
            Persistent.states.winter.enable = !Persistent.states.winter.enable
        }
        function set(season: string): void {
            const s = (season || "").toLowerCase()
            if (s === "off" || s === "none" || s === "") {
                Persistent.states.winter.enable = false
            } else if (s === "auto") {
                Persistent.states.winter.season = "auto"
                Persistent.states.winter.enable = true
            } else if (s === "winter" || s === "spring" || s === "summer" || s === "autumn") {
                Persistent.states.winter.season = s
                Persistent.states.winter.enable = true
            }
        }
        function cycle(): void {
            const order = ["winter", "spring", "summer", "autumn"]
            if (!Persistent.states.winter.enable) {
                Persistent.states.winter.season = "winter"
                Persistent.states.winter.enable = true
                return
            }
            const idx = order.indexOf(root.activeSeason)
            if (idx < 0 || idx === order.length - 1) {
                Persistent.states.winter.season = "auto"
                Persistent.states.winter.enable = false
            } else {
                Persistent.states.winter.season = order[idx + 1]
            }
        }
    }

     CompositorGlobalShortcut {
        name: "centeredWallpaperToggle"
        description: "Toggles centered wallpaper"
        onPressed: {
            Config.options.background.centeredWallpaper = !Config.options.background.centeredWallpaper
        }
    }
}