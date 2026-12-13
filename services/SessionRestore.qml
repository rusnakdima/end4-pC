pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common

/**
 * hypr-persist bridge.
 *
 * All command and JSON handling lives in sessionctl.sh so this service only
 * publishes state: whether the AUR tool is installed, the saved sessions and
 * the outcome of the last action. The IPC target mirrors HyprlandSessionGuard
 * so keybinds can drive the same actions as the bar menu:
 *   qs ipc call sessionRestore save work
 */
Singleton {
    id: root

    readonly property string helperPath: Quickshell.shellPath("scripts/hypr-session-restore/sessionctl.sh")

    property bool available: false
    property bool busy: false
    property string error: ""
    property string lastAction: ""
    property list<var> sessions: []
    // The checkbox mirrors hypr-persist's own restore_on_start setting.
    property bool restoreOnStart: true
    // Exit callback queued until the prepare action has finished.
    property var pendingExitCallback: null
    // A checkbox write may still be in flight when an exit button is pressed.
    // Queue a real prepare-exit instead of reusing that write's completion.
    property bool pendingPrepareExit: false
    property bool pendingPrepareExitEnabled: true
    property bool exitCommitted: false
    // A restore requested while the session is locked. Placement dispatches
    // behind the lock screen do not stick, so the request is queued and run
    // once, right after unlock (see the GlobalStates watcher below).
    property bool pendingRestore: false
    property string pendingRestoreName: ""

    // Never let a hung hypr-persist save hold logout/reboot/shutdown forever.
    Timer {
        id: exitTimeout
        interval: 2500
        repeat: false
        onTriggered: {
            if (!root.exitCommitted && root.lastAction === "prepare-exit") {
                console.warn("[SessionRestore] prepare-exit timed out; continuing logout")
                root.finishExit()
            }
        }
    }

    function finishExit(): void {
        if (root.exitCommitted) return
        root.exitCommitted = true
        exitTimeout.stop()
        root.busy = false
        root.pendingPrepareExit = false
        if (actionProc.running) actionProc.running = false
        const callback = root.pendingExitCallback
        root.pendingExitCallback = null
        if (callback !== null && callback !== undefined) callback()
    }

    function parse(raw): var {
        try { return JSON.parse(raw) } catch (e) { return null }
    }

    function refresh(): void {
        statusProc.running = false;
        statusProc.running = true;
        listProc.running = false;
        listProc.running = true;
    }

    function runAction(args, label): void {
        if (root.busy) return;
        root.busy = true;
        root.error = "";
        root.lastAction = label;
        actionProc.command = ["bash", root.helperPath].concat(args);
        actionProc.running = true;
    }

    function save(name): void {
        const n = (name ?? "").trim();
        root.runAction(n ? ["save", n] : ["save"], "save");
    }

    function restore(name): void {
        const n = (name ?? "").trim();
        if (root.busy) return;
        // Behind the lock screen the launches and placement dispatches do
        // not stick (and their failures are invisible), so queue the restore
        // and run it as soon as the session unlocks.
        if (GlobalStates.screenLocked) {
            root.pendingRestore = true;
            root.pendingRestoreName = n;
            root.notify(Translation.tr("Session restore will run after unlock"));
            return;
        }
        // hypr-persist waits for slow-starting apps before it exits. Tell the
        // user immediately instead of leaving the menu closed and silent for
        // up to a minute.
        if (root.available) root.notify(Translation.tr("Restoring session…"));
        root.runAction(n ? ["restore", n] : ["restore"], "restore");
    }

    function remove(name): void {
        const n = (name ?? "").trim();
        if (n) root.runAction(["delete", n], "delete");
    }

    function setRestoreOnStart(value: bool): void {
        // Reflect the click immediately; statusProc confirms it afterwards.
        root.restoreOnStart = value;
        root.runAction(["set-restore", value ? "on" : "off"], "set-restore");
    }

    function startPrepareExit(enabled: bool): void {
        root.busy = true;
        root.error = "";
        root.exitCommitted = false;
        root.lastAction = "prepare-exit";
        actionProc.command = ["bash", root.helperPath,
            "prepare-exit", enabled ? "on" : "off"];
        actionProc.running = true;
        exitTimeout.restart();
    }

    function prepareExit(enabled: bool, callback: var): void {
        root.pendingExitCallback = callback;
        root.exitCommitted = false;
        if (root.busy) {
            root.pendingPrepareExit = true;
            root.pendingPrepareExitEnabled = enabled;
            return;
        }
        root.startPrepareExit(enabled);
    }

    function notify(message): void {
        Quickshell.execDetached(["notify-send", "-a", "Shell", Translation.tr("Session restore"), message]);
    }

    // kitty is excluded from hypr-persist (see hypr-persist.toml), so the
    // daemon's autosave never records a terminal we later want back.
    // Snapshot open terminals every minute into the sidecar sessionctl
    // merges at reconcile; shutdown paths that skip prepare-exit (tty
    // reboot, forced poweroff) still restore kitty, 60 s stale like the
    // daemon's own saves. First snapshot immediately once availability
    // is known, so even a quick reboot after login keeps the terminal.
    onAvailableChanged: {
        if (available) terminalSnapshotProc.running = true;
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.available
        onTriggered: terminalSnapshotProc.running = true
    }

    Process {
        id: terminalSnapshotProc
        command: ["bash", root.helperPath, "snapshot-terminal"]
    }

    Component.onCompleted: root.refresh()

    Connections {
        target: GlobalStates
        function onScreenLockedChanged(): void {
            if (!GlobalStates.screenLocked && root.pendingRestore) {
                const name = root.pendingRestoreName;
                root.pendingRestore = false;
                root.pendingRestoreName = "";
                root.restore(name);
            }
        }
    }

    Process {
        id: statusProc
        command: ["bash", root.helperPath, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = root.parse(text);
                if (!d) return;
                root.available = d.available === true;
                if (d.restoreOnStart !== undefined)
                    root.restoreOnStart = d.restoreOnStart === true;
                root.error = d.error || "";
            }
        }
    }

    Process {
        id: listProc
        command: ["bash", root.helperPath, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = root.parse(text);
                if (d && d.ok) root.sessions = d.sessions ?? [];
            }
        }
    }

    Process {
        id: actionProc
        command: ["bash", root.helperPath, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.busy = false;
                const d = root.parse(text);
                if (!d || !d.ok) {
                    root.error = (d && d.error) || Translation.tr("Session restore action failed");
                } else {
                    root.error = "";
                    if (d.restoreOnStart !== undefined)
                        root.restoreOnStart = d.restoreOnStart === true;
                    switch (root.lastAction) {
                        case "save": root.notify(Translation.tr("Session saved")); break;
                        case "restore": root.notify(Translation.tr("Session restored to its workspaces")); break;
                        case "delete": root.notify(Translation.tr("Session deleted")); break;
                    }
                }
                root.refresh();
                if (root.pendingPrepareExit) {
                    root.pendingPrepareExit = false;
                    root.startPrepareExit(root.pendingPrepareExitEnabled);
                    return;
                }
                if (root.lastAction === "prepare-exit") root.finishExit();
            }
        }
    }

    IpcHandler {
        target: "sessionRestore"
        function status(): string {
            return JSON.stringify({
                available: root.available,
                busy: root.busy,
                error: root.error,
                sessions: root.sessions
            });
        }
        function list(): string { return JSON.stringify(root.sessions); }
        function restoreOnStart(): string { return JSON.stringify(root.restoreOnStart); }
        function setRestoreOnStart(value: bool): string {
            root.setRestoreOnStart(value);
            return "ok";
        }
        function refresh(): string { root.refresh(); return "ok"; }
        function save(name: string): string { root.save(name); return "ok"; }
        function restore(name: string): string { root.restore(name); return "ok"; }
        function remove(name: string): string { root.remove(name); return "ok"; }
    }
}
