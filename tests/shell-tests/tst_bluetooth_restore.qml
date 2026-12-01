import QtQuick
import QtTest
import qs.services

/**
 * A hard shell reload recreates every QML singleton, and with it the shell's
 * PipeWire/BlueZ clients. On some devices that briefly drops the Bluetooth
 * link. The reload snapshot must therefore record what was connected before
 * the reload and restore exactly those devices afterwards -- and must not
 * replay an old snapshot on a cold boot or after the user disconnected them.
 */
TestCase {
    id: testCase
    name: "BluetoothRestore"
    when: true

    function test_only_devices_lost_by_the_reload_are_reconnected() {
        const missing = BluetoothRestore.devicesNeedingReconnect(
            ["AA:BB:CC:DD:EE:FF", "11:22:33:44:55:66", "FF:EE:DD:CC:BB:AA"],
            ["AA:BB:CC:DD:EE:FF", "FF:EE:DD:CC:BB:AA"]);
        compare(missing.length, 1);
        compare(missing[0], "11:22:33:44:55:66");
    }

    function test_no_reconnect_when_nothing_or_everything_is_connected() {
        compare(BluetoothRestore.devicesNeedingReconnect([], ["AA:BB"]).length, 0);
        compare(BluetoothRestore.devicesNeedingReconnect(null, null).length, 0);
        compare(BluetoothRestore.devicesNeedingReconnect(
            ["AA:BB"], ["AA:BB"]).length, 0);
    }

    function test_snapshot_ignored_when_stale_or_malformed() {
        verify(!BluetoothRestore.stateIsFresh(null));
        verify(!BluetoothRestore.stateIsFresh({ devices: ["AA:BB"] }));
        verify(!BluetoothRestore.stateIsFresh({ at: "yesterday", devices: ["AA:BB"] }));
        verify(!BluetoothRestore.stateIsFresh({
            at: Date.now() - 200000, devices: ["AA:BB"] }));
    }

    function test_fresh_snapshot_is_accepted() {
        verify(BluetoothRestore.stateIsFresh({
            at: Date.now() - 1000, devices: ["AA:BB"] }));
    }

    function test_snapshot_accepts_connected_addresses() {
        const snapshot = BluetoothRestore.snapshotState(
            [{ address: "AA:BB" }, { address: "CC:DD" }]);
        compare(snapshot.devices.length, 2);
        compare(snapshot.devices[0], "AA:BB");
        verify(Number.isFinite(snapshot.at));
    }
}
