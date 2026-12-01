import QtQuick
import QtTest
import qs.services

TestCase {
    id: testCase
    name: "WifiSettingsPage"
    when: true

    property var page: null

    function init() {
        const component = Qt.createComponent("modules/ii/settings/pages/WifiConfig.qml");
        compare(component.status, Component.Ready,
            "Wi-Fi page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Wi-Fi page failed to instantiate");
    }

    function cleanup() {
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;
    }

    function test_page_has_the_three_wifi_sections() {
        verify(testCase.page.connectionSectionItem !== null, "the Connection section is missing");
        verify(testCase.page.availableSectionItem !== null, "the Available networks section is missing");
        verify(testCase.page.savedSectionItem !== null, "the Saved networks section is missing");
    }

    function test_page_has_a_wifi_toggle_bound_to_the_service() {
        const toggle = testCase.page.enabledSwitchItem;
        verify(toggle !== null, "the Wi-Fi switch is missing");
        compare(toggle.checked, Network.wifiEnabled);
    }

    function test_empty_state_is_shown_when_there_are_no_networks() {
        const empty = testCase.page.emptyStateItem;
        verify(empty !== null, "the empty-state label is missing");
        if (Network.friendlyWifiNetworks.length === 0)
            verify(empty.visible, "an empty network list must show the empty state");
    }

    function test_connect_and_forget_actions_are_exposed() {
        verify(typeof testCase.page.connectNetwork === "function",
            "the page has no connect action");
        verify(typeof testCase.page.forgetNetwork === "function",
            "the page has no forget action");
        verify(typeof testCase.page.disconnectNetwork === "function",
            "the page has no disconnect action");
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

    function test_available_rows_paint_scanned_ssids() {
        const aps = Network.friendlyWifiNetworks;
        if (aps.length === 0) return; // no Wi-Fi hardware on this runner
        const rows = collectItems(testCase.page.availableSectionItem,
            item => item.text === aps[0].ssid && item.visible);
        verify(rows.length > 0,
            "the first scanned access point must be visible in Available networks");
    }

    function test_expanded_network_row_shows_its_action_buttons() {
        const aps = Network.friendlyWifiNetworks;
        if (aps.length === 0) return;
        const rows = collectItems(testCase.page.availableSectionItem,
            item => item.wifiNetwork !== undefined && item.expanded !== undefined);
        verify(rows.length > 0, "no Wi-Fi row was created");
        const row = rows[0];
        row.expanded = true;
        const buttons = collectItems(testCase.page.availableSectionItem,
            item => item.buttonText === "Connect" || item.buttonText === "Disconnect");
        verify(buttons.length > 0 && buttons.some(button => button.visible),
            "an expanded network row must show its Connect/Disconnect button");
        tryVerify(() => row.height > 48, 1000,
            "an expanded row must grow so its buttons are not clipped");
    }

    function test_scan_parsing_keeps_every_access_point() {
        const fixture = [
            "no:55:2412 MHz:Home WiFi:aa\\:bb\\:cc:WPA2",
            "no:50:5180 MHz:Home WiFi:dd\\:ee\\:ff:WPA2",
            "yes:80:5180 MHz:Home WiFi-5G:11\\:22\\:33:WPA2"
        ].join("\n");
        const aps = Network.parseWifiScan(fixture);
        compare(aps.length, 3,
            "two APs with the same SSID must both stay in the scanned list");
        compare(aps.filter(ap => ap.ssid === "Home WiFi").length, 2,
            "same-SSID access points must not be collapsed");
        compare(aps[0].bssid, "aa:bb:cc",
            "escaped colons in BSSIDs must be restored");
        compare(aps[2].active, true,
            "the in-use access point must stay marked active");
    }

    function test_available_rows_use_the_full_network_item() {
        // The right-pane item owns the password prompt and failure state;
        // the settings page must reuse it instead of a bare connect button.
        const aps = Network.friendlyWifiNetworks;
        if (aps.length === 0) return;
        const rows = collectItems(testCase.page.availableSectionItem,
            item => item.wifiNetwork !== undefined);
        verify(rows.length > 0,
            "available networks must paint the full WifiNetworkItem delegate");
    }
}
