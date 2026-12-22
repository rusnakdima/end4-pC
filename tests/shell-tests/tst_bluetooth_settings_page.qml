import QtQuick
import QtTest
import qs
import qs.services

TestCase {
    id: testCase
    name: "BluetoothSettingsPage"
    when: true

    property var page: null

    function init() {
        const component = Qt.createComponent("modules/ii/settings/pages/BluetoothConfig.qml");
        compare(component.status, Component.Ready,
            "Bluetooth page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Bluetooth page failed to instantiate");
    }

    function cleanup() {
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;
    }

    function test_page_has_the_three_bluetooth_sections() {
        verify(testCase.page.bluetoothSectionItem !== null, "the Bluetooth section is missing");
        verify(testCase.page.pairedSectionItem !== null, "the Paired devices section is missing");
        verify(testCase.page.nearbySectionItem !== null, "the Nearby devices section is missing");
    }

    function test_page_has_an_enable_switch_bound_to_the_service() {
        const toggle = testCase.page.enabledSwitchItem;
        verify(toggle !== null, "the Bluetooth switch is missing");
        compare(toggle.checked, BluetoothStatus.enabled);
    }

    function test_empty_state_is_shown_when_there_are_no_devices() {
        const empty = testCase.page.emptyStateItem;
        verify(empty !== null, "the empty-state label is missing");
        if (BluetoothStatus.friendlyDeviceList.length === 0)
            verify(empty.visible, "an empty device list must show the empty state");
    }

    function test_connect_pair_and_forget_actions_are_exposed() {
        verify(typeof testCase.page.connectDevice === "function", "no connect action");
        verify(typeof testCase.page.pairDevice === "function", "no pair action");
        verify(typeof testCase.page.forgetDevice === "function", "no forget action");
    }

    function test_paired_empty_state_ignores_nearby_only_devices() {
        const nearby = [{ address: "AA:BB", name: "Nearby", paired: false, connected: false }];
        testCase.page.connectedDevices = [];
        testCase.page.pairedDevices = [];
        testCase.page.nearbyDevices = nearby;
        verify(testCase.page.emptyStateItem.visible,
            "a nearby-only device must not leave the paired card blank");
        testCase.page.pairedDevices = [{ address: "CC:DD", name: "Paired", paired: true, connected: false }];
        verify(!testCase.page.emptyStateItem.visible,
            "a paired device must hide the paired empty state");
    }

    function collectItems(rootItem, predicate, out) {
        const found = out ?? [];
        if (!rootItem) return found;
        for (const child of (rootItem.children ?? [])) {
            if (predicate(child)) found.push(child);
            collectItems(child, predicate, found);
        }
        return found;
    }

    function test_paired_device_icon_uses_a_material_symbol_name() {
        testCase.page.connectedDevices = [];
        testCase.page.pairedDevices = [{
            address: "AA:BB", name: "Headset", icon: "audio-headset",
            paired: true, connected: false, battery: 0, batteryAvailable: false
        }];
        const icons = collectItems(testCase.page.pairedSectionItem,
            item => item.iconSize !== undefined && item.text !== undefined);
        const names = icons.map(icon => icon.text);
        verify(names.indexOf("headphones") >= 0,
            "a BlueZ audio-headset icon must render as the Material headphones symbol, got "
            + JSON.stringify(names));
    }

    function test_settings_button_opens_the_bluetooth_detail() {
        const savedDetail = GlobalStates.settingsDetail;
        GlobalStates.settingsDetail = null;
        testCase.page.connectedDevices = [];
        testCase.page.pairedDevices = [{
            address: "AA:BB", name: "Headset", icon: "audio-headset",
            paired: true, connected: false, battery: 0.7, batteryAvailable: true
        }];
        const buttons = collectItems(testCase.page.pairedSectionItem,
            item => item.buttonIcon === "settings");
        verify(buttons.length > 0, "the paired device row has no Settings button");
        buttons[0].clicked();
        verify(GlobalStates.settingsDetail !== null, "the Settings button did not set a detail record");
        compare(GlobalStates.settingsDetail.kind, "bluetooth");
        compare(GlobalStates.settingsDetail.key, "AA:BB");
        GlobalStates.settingsDetail = savedDetail;
    }

    function test_device_battery_is_a_percentage() {
        testCase.page.connectedDevices = [];
        testCase.page.pairedDevices = [{
            address: "AA:BB", name: "Headset", icon: "audio-headset",
            paired: true, connected: false, battery: 0.7, batteryAvailable: true
        }];
        const labels = collectItems(testCase.page.pairedSectionItem,
            item => item.text === "70%");
        verify(labels.length > 0,
            "a 0.7 battery fraction must render as 70%, not a raw fraction");
    }

    function test_action_errors_are_surfaced() {
        verify(typeof BluetoothStatus.lastActionError === "string",
            "the Bluetooth service must expose action errors");
        const label = testCase.page.errorLabelItem;
        verify(label !== null, "the page has no action-error label");
        testCase.page.actionError = "Pair failed";
        verify(label.visible, "a failed action must show an error");
        compare(label.text, "Pair failed");
    }

    function test_action_output_json_is_not_treated_as_an_error() {
        const saved = BluetoothStatus.lastActionError;
        BluetoothStatus.lastActionError = "";
        BluetoothStatus.applyActionOutput('{"available":true,"enabled":true}');
        compare(BluetoothStatus.lastActionError, "",
            "the helper's state JSON must not become an error");
        BluetoothStatus.applyActionOutput('{"available":true,"lastActionError":"Pair failed"}');
        compare(BluetoothStatus.lastActionError, "Pair failed",
            "an explicit action failure must be surfaced");
        BluetoothStatus.lastActionError = saved;
    }

    function test_filter_devices_matches_name_and_address() {
        const list = [
            { name: "Headset", address: "AA:BB" },
            { name: "", address: "CC:DD" },
            { name: "Phone", address: "EE:FF" }
        ];
        compare(testCase.page.filterDevices(list, "").length, 3,
            "an empty query must keep every device");
        compare(testCase.page.filterDevices(list, "head").length, 1);
        compare(testCase.page.filterDevices(list, "HEAD").length, 1,
            "matching must ignore case");
        compare(testCase.page.filterDevices(list, "cc:dd").length, 1,
            "an unnamed device must still be findable by address");
        compare(testCase.page.filterDevices(list, "zz").length, 0);
    }

    function test_paired_search_filters_the_rows() {
        testCase.page.connectedDevices = [];
        testCase.page.pairedDevices = [
            { address: "AA:BB", name: "Headset", icon: "", paired: true, connected: false },
            { address: "CC:DD", name: "Phone", icon: "", paired: true, connected: false }
        ];
        testCase.page.pairedSearchItem.text = "phone";
        compare(testCase.page.filteredPairedDevices.length, 1);
        compare(testCase.page.filteredPairedDevices[0].address, "CC:DD");
        verify(!testCase.page.emptyStateItem.visible,
            "a matching paired device must hide the empty state");
        testCase.page.pairedSearchItem.text = "zzz";
        compare(testCase.page.filteredPairedDevices.length, 0);
        verify(testCase.page.emptyStateItem.visible,
            "a filtered-out paired list must show the empty state");
        testCase.page.pairedSearchItem.text = "";
        compare(testCase.page.filteredPairedDevices.length, 2,
            "clearing the field must bring every paired device back");
    }

    function test_nearby_search_filters_the_rows() {
        testCase.page.nearbyDevices = [
            { address: "AA:BB", name: "Speaker", icon: "", paired: false, connected: false },
            { address: "CC:DD", name: "Keyboard", icon: "", paired: false, connected: false }
        ];
        testCase.page.nearbySearchItem.text = "key";
        compare(testCase.page.filteredNearbyDevices.length, 1);
        compare(testCase.page.filteredNearbyDevices[0].name, "Keyboard");
        testCase.page.nearbySearchItem.text = "";
    }
}
