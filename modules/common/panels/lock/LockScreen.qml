pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    required property Component lockSurface
    property alias context: lockContext
    property Component sessionLockSurface: WlSessionLockSurface {
        id: sessionLockSurface
        color: "transparent"
        Loader {
            active: GlobalStates.screenLocked
            anchors.fill: parent
            // No fade-out: the lock surface must be destroyed the instant the
            // session unlocks, otherwise a transparent full-screen surface lingers
            // and swallows input (PiP windows in particular never get it back).
            opacity: active ? 1 : 0
            sourceComponent: root.lockSurface
        }
    }

    Process {
        id: unlockKeyringProc
        onExited: (exitCode, exitStatus) => {
            KeyringStorage.fetchKeyringData();
        }
    }
    function unlockKeyring() {
        unlockKeyringProc.exec({
            environment: ({
                "UNLOCK_PASSWORD": lockContext.currentText
            }),
            command: ["bash", "-c", Quickshell.shellPath("scripts/keyring/unlock.sh")]
        })
    }

    // Ask SDDM to bring up its greeter. This deliberately leaves the current
    // session locked: the user's apps keep running on their own VT and the
    // WlSessionLock is still held when they come back.
    Process {
        id: switchUserProc
        function switchToGreeter() {
            console.log("[Lock] Switch user: asking SDDM for the greeter");
            exec({
                command: ["dbus-send", "--system", "--dest=org.freedesktop.DisplayManager",
                          "/org/freedesktop/DisplayManager/Seat0",
                          "org.freedesktop.DisplayManager.Seat.SwitchToGreeter"]
            })
        }
        onExited: (exitCode) => {
            if (exitCode !== 0) console.warn("Switch user: SDDM greeter request failed", exitCode)
        }
    }

    // This stores all the information shared between the lock surfaces on each screen.
    // https://github.com/quickshell-mirror/quickshell-examples/tree/master/lockscreen
    LockContext {
        id: lockContext

        Connections {
            target: GlobalStates
            function onScreenLockedChanged() {
                if (GlobalStates.screenLocked) {
                    lockContext.reset();
                    lockContext.tryFingerUnlock();
                }
            }
        }

        onUnlocked: (targetAction) => {
            // Hand off to SDDM without unlocking: the session stays locked and
            // its apps keep running, so the user can come back to them later.
            if (targetAction === LockContext.ActionEnum.SwitchUser) {
                switchUserProc.switchToGreeter();
                return;
            }
            // Perform the target action if it's not just unlocking
            if (targetAction == LockContext.ActionEnum.Poweroff) {
                Session.poweroff();
                return;
            } else if (targetAction == LockContext.ActionEnum.Reboot) {
                Session.reboot();
                return;
            }

            // Unlock the keyring if configured to do so
            if (Config.options.lock.security.unlockKeyring) root.unlockKeyring(); // Async

            // Unlock the screen before exiting, or the compositor will display a
            // fallback lock you can't interact with.
            GlobalStates.screenLocked = false;

            // Reset
            lockContext.reset();

            // Post-unlock actions
            if (lockContext.alsoInhibitIdle) {
                lockContext.alsoInhibitIdle = false;
                Idle.toggleInhibit(true);
            }
        }
    }

    WlSessionLock {
        id: lock
        // With hyprlock enabled this surface must never become active: a
        // Quickshell reload destroys it and Hyprland shows its dead-lock
        // screen. Hyprlock is the independent lock client in that mode.
        locked: GlobalStates.screenLocked && !Config.options.lock.useHyprlock
        surface: root.sessionLockSurface
        onSecureChanged: {
            console.log(`[Lock] session lock secure: ${lock.secure}`);
            if (lock.secure)
                GlobalStates.startupLockPending = false;
        }
    }

    function lock() {
        GlobalStates.lock();
    }

    IpcHandler {
        target: "lock"

        function activate(): void {
            root.lock();
        }
        function focus(): void {
            lockContext.shouldReFocus();
        }
        // Read-only lock state for tooling: sync.sh refuses to touch the
        // live config while locked, because a config hot-reload tears down
        // the session-lock surface and Hyprland shows its "lockscreen app
        // died" screen with no way back but a relogin.
        function status(): string {
            if (!GlobalStates.screenLocked) return "unlocked";
            return lock.secure ? "locked-secure" : "locked-insecure";
        }
    }

    CompositorGlobalShortcut {
        name: "lock"
        description: "Locks the screen"

        onPressed: {
            root.lock()
        }
    }

    CompositorGlobalShortcut {
        name: "lockFocus"
        description: "Re-focuses the lock screen. This is because Hyprland after waking up for whatever reason"
            + "decides to keyboard-unfocus the lock screen"

        onPressed: {
            lockContext.shouldReFocus();
        }
    }

    function initIfReady() {
        if (!Config.ready || !Persistent.ready) return;
        if (Config.options.lock.launchOnStartup && Persistent.isNewHyprlandInstance) {
            root.lock();
        } else {
            KeyringStorage.fetchKeyringData();
            GlobalStates.startupLockPending = false;
        }
    }
    Connections {
        target: Config
        function onReadyChanged() {
            root.initIfReady();
        }
    }
    Connections {
        target: Persistent
        function onReadyChanged() {
            root.initIfReady();
        }
    }
}