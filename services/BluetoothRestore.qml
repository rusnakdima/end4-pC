pragma Singleton
pragma ComponentBehavior: Bound

import qs.services
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Keep Bluetooth devices connected across a hard shell reload.
 *
 * GlobalStates.requestShellReload() performs Quickshell.reload(true), which
 * recreates every window and singleton -- and with them the shell's PipeWire
 * and BlueZ clients. On some headsets that briefly drops the link, even
 * though BlueZ still reports the device as paired. Remember what was
 * connected immediately before the reload and reconnect only the devices
 * that did not come back on their own.
 *
 * The snapshot lives in tmpfs-backed shell state and is consumed once, so a
 * cold boot long after a reload, or a device the user disconnected on
 * purpose, is never silently reconnected.
 */
Singleton {
    id: root

    // Anything older than this is a leftover, not a reload in progress.
    readonly property int maxSnapshotAgeMs: 120000
    // Give BlueZ/WirePlumber time to re-appear after the new engine starts.
    readonly property int restoreDelayMs: 2500

    // Must NOT be Quickshell.statePath(): a hard reload starts a new engine
    // generation with a new by-shell/<id> directory, so the old generation's
    // snapshot would be unreadable by the one that has to restore it. The
    // runtime dir is stable across reloads and cleared on reboot, like the
    // lock and reload markers in GlobalStates.
    readonly property string snapshotPath: `${Quickshell.env("XDG_RUNTIME_DIR") ?? "/tmp"}/end4pc-bt-reload.json`

    FileView {
        id: snapshotFile
        path: root.snapshotPath
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        watchChanges: false
        printErrors: false
    }

    function snapshotState(devices): var {
        const seen = {};
        const out = [];
        for (const device of devices ?? []) {
            const address = String(device?.address ?? device ?? "");
            if (!address || seen[address]) continue;
            seen[address] = true;
            out.push(address);
        }
        return { at: Date.now(), devices: out };
    }

    // Pure decision: which remembered devices are no longer connected?
    function devicesNeedingReconnect(snapshot, current): var {
        const live = {};
        for (const device of current ?? []) {
            const address = String(device?.address ?? device ?? "");
            if (address) live[address] = true;
        }
        const missing = [];
        for (const device of snapshot ?? []) {
            const address = String(device?.address ?? device ?? "");
            if (address && !live[address] && missing.indexOf(address) < 0)
                missing.push(address);
        }
        return missing;
    }

    function stateIsFresh(state): bool {
        if (!state || !Array.isArray(state.devices) || !Number.isFinite(state.at))
            return false;
        const age = Date.now() - state.at;
        return age >= 0 && age < root.maxSnapshotAgeMs;
    }

    // Called by GlobalStates immediately before Quickshell.reload(true).
    function snapshot(): void {
        snapshotFile.setText(JSON.stringify(
            root.snapshotState(BluetoothStatus.connectedDevices)));
    }

    // Called once by the freshly loaded engine, after the audio/BT stack has
    // settled. A fresh snapshot is consumed whether or not it needed work, so
    // a later reload with no BT devices cannot replay an old decision.
    function restoreIfNeeded(): void {
        let state = null;
        try {
            state = JSON.parse(snapshotFile.text());
        } catch (error) {
            return;
        }
        if (!root.stateIsFresh(state)) return;
        snapshotFile.setText("");
        if (state.devices.length === 0) return;
        const missing = root.devicesNeedingReconnect(
            state.devices, BluetoothStatus.connectedDevices);
        if (missing.length === 0) return;
        // One batched invocation: BluetoothStatus.actionProc stops a running
        // process on exec(), so separate calls would cancel each other.
        BluetoothStatus.runActions(missing.map(mac => ["connect", mac]));
    }

    Timer {
        id: restoreTimer
        interval: root.restoreDelayMs
        repeat: false
        onTriggered: root.restoreIfNeeded()
    }

    // Referenced from shell.qml's Component.onCompleted so the singleton and
    // its restore timer exist in every freshly loaded engine.
    function ensureLoaded(): void {
        restoreTimer.restart()
    }
}
