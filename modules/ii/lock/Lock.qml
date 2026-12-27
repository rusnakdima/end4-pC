pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.panels.lock
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

LockScreen {
    id: root

    property string lastProcessedLockWall: ""
    property bool lastProcessedDarkmode: Appearance.m3colors.darkmode
    // Focused window and workspace at lock time. On unlock we refocus that
    // exact window without changing workspace; the old last-focus dispatch
    // jumped to another workspace and looked like a teleport.
    property string preLockWindowAddress: ""
    property int preLockWorkspaceId: -1

    lockSurface: LockSurface {
        context: root.context
    }

    Process {
        id: lockThemeProc
        command: ["bash", "-c",
            `${Directories.wallpaperSwitchScriptPath} --mode ${Appearance.m3colors.darkmode ? "dark" : "light"} --colors_lock --image '${Config.options.background.lockWall}'`
        ]
        onExited: {
            MaterialThemeLoader.useLockTheme()
            root.lastProcessedLockWall = Config.options.background.lockWall
            root.lastProcessedDarkmode = Appearance.m3colors.darkmode
        }
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            var wallChanged = Config.options.background.lockWall !== root.lastProcessedLockWall
            var modeChanged = Appearance.m3colors.darkmode !== root.lastProcessedDarkmode

            if (GlobalStates.screenLocked) {
                if (Config.options.background.lockWall !== "" && (wallChanged || modeChanged)) {
                    lockThemeProc.running = true
                } else if (Config.options.background.lockWall !== "") {
                    MaterialThemeLoader.useLockTheme()
                }
                // The background window moves to the Overlay layer and paints
                // an opaque wallpaper/still over every output, so there is no
                // need to swap workspaces to hide windows - swapping moved the
                // user away and back to an empty workspace on every lock.
                if (WM.compositor === "hyprland") {
                    const top = ToplevelManager.activeToplevel
                    const addr = top?.HyprlandToplevel?.address ?? ""
                    root.preLockWindowAddress = addr === "" ? ""
                        : (addr.startsWith("0x") ? addr : "0x" + addr)
                    root.preLockWorkspaceId = Hyprland.focusedMonitor?.activeWorkspace?.id ?? -1
                }
            } else {
                if (Config.options.background.lockWall !== "") {
                    MaterialThemeLoader.useLiveTheme()
                }
                const address = root.preLockWindowAddress
                const workspaceId = root.preLockWorkspaceId
                root.preLockWindowAddress = ""
                root.preLockWorkspaceId = -1
                // Re-focus the window that was focused before locking (PiP
                // windows need input back immediately). Never switch
                // workspace: if the active workspace changed while locked,
                // leave the user where they are.
                Qt.callLater(() => {
                    if (WM.compositor !== "hyprland" || address === "") return
                    const current = Hyprland.focusedMonitor?.activeWorkspace?.id ?? -1
                    if (workspaceId < 0 || current !== workspaceId) return
                    Hyprland.dispatch(`hl.dsp.focus({ window = "address:${address}" })`);
                });
            }
        }
    }
}
