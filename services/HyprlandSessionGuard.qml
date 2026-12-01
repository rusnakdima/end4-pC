pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Detects a shell bound to a dead Hyprland instance.
 *
 * A crashed compositor leaves a runtime directory with no .socket.sock. If the
 * shell inherits that signature (from the lock watchdog or a reload), every
 * hyprctl call returns an error string instead of JSON and no global shortcut
 * can register. The visible result is an overview without windows, workspace
 * buttons without app icons, and dead shortcuts — with no obvious error in the
 * UI. Report the exact mismatch in the log and over IPC so the cause is known
 * immediately instead of being rediscovered from a wall of parse errors.
 */
Singleton {
    id: root

    readonly property string signature: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ?? ""
    readonly property string helperPath: Quickshell.shellPath("scripts/hyprland/live-hypr-instance.sh")
    property string liveSignature: ""

    Process {
        id: detectProc
        command: ["bash", root.helperPath]
        stdout: StdioCollector {
            id: detectOutput
            onStreamFinished: {
                const live = detectOutput.text.trim();
                root.liveSignature = live;
                if (live === "" || live === root.signature) return;
                console.warn("[session] HYPRLAND_INSTANCE_SIGNATURE=" + root.signature
                    + " has no live .socket.sock; live instance=" + live);
                console.warn("[session] restart the shell bound to " + live
                    + " to restore shortcuts, overview and workspace app icons");
            }
        }
    }

    function check(): void {
        detectProc.running = false;
        detectProc.running = true;
    }

    IpcHandler {
        target: "hyprSession"
        function status(): string {
            return JSON.stringify({
                signature: root.signature,
                live: root.liveSignature,
                stale: root.liveSignature !== "" && root.liveSignature !== root.signature
            });
        }
    }
}
