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

    function notify(message): void {
        Quickshell.execDetached(["notify-send", "-a", "Shell", Translation.tr("Session restore"), message]);
    }

    Component.onCompleted: root.refresh()

    Process {
        id: statusProc
        command: ["bash", root.helperPath, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = root.parse(text);
                if (!d) return;
                root.available = d.available === true;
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
                    switch (root.lastAction) {
                        case "save": root.notify(Translation.tr("Session saved")); break;
                        case "restore": root.notify(Translation.tr("Session restored to its workspaces")); break;
                        case "delete": root.notify(Translation.tr("Session deleted")); break;
                    }
                }
                root.refresh();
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
        function refresh(): string { root.refresh(); return "ok"; }
        function save(name: string): string { root.save(name); return "ok"; }
        function restore(name: string): string { root.restore(name); return "ok"; }
        function remove(name: string): string { root.remove(name); return "ok"; }
    }
}
