import QtQuick
import QtTest
import qs
import qs.modules.common

TestCase {
    id: testCase
    name: "SettingsNewPanes"
    when: true

    function hasSection(item, title) {
        if (item === null || item === undefined) return false;
        if (item.title === title) return true;
        for (const child of (item.children ?? [])) {
            if (testCase.hasSection(child, title)) return true;
        }
        return false;
    }

    function loadPage(file) {
        const component = Qt.createComponent("modules/ii/settings/pages/" + file);
        compare(component.status, Component.Ready, file + " failed to load: " + component.errorString());
        const item = component.createObject(null, { width: 800, height: 600 });
        verify(item !== null, file + " could not be created");
        return item;
    }

    function test_sound_page_has_sound_section() {
        const page = testCase.loadPage("SoundConfig.qml");
        verify(testCase.hasSection(page, "Sound"), "Sound page must have a Sound section");
        page.destroy();
    }

    function test_notifications_page_has_notifications_section() {
        const page = testCase.loadPage("NotificationsConfig.qml");
        verify(testCase.hasSection(page, "Notifications"), "Notifications page must have a Notifications section");
        page.destroy();
    }

    function test_menu_bar_page_has_menu_bar_section() {
        const page = testCase.loadPage("MenuBarConfig.qml");
        verify(testCase.hasSection(page, "Menu Bar"), "Menu Bar page must have a Menu Bar section");
        page.destroy();
    }

    function test_network_page_has_sections_and_actions() {
        const page = testCase.loadPage("NetworkConfig.qml");
        verify(testCase.hasSection(page, "Network & internet"), "Network page must have a Network & internet section");
        verify(typeof page.vpnConnect === "function", "Network page must expose vpnConnect(uuid)");
        verify(typeof page.hotspotToggle === "function", "Network page must expose hotspotToggle()");
        page.destroy();
    }

    function collectButtons(item, out) {
        if (item === null || item === undefined) return out;
        if (item.buttonText !== undefined && item.buttonIcon !== undefined) out.push(item);
        for (const child of (item.children ?? [])) testCase.collectButtons(child, out);
        return out;
    }

    function test_network_page_links_both_connectivity_panes() {
        const page = testCase.loadPage("NetworkConfig.qml");
        const buttons = testCase.collectButtons(page, []);
        const icons = buttons.map(button => button.buttonIcon);
        verify(icons.indexOf("wifi") !== -1,
            "Network must link the Wi-Fi settings pane, got " + JSON.stringify(icons));
        verify(icons.indexOf("bluetooth") !== -1,
            "Network must link the Bluetooth settings pane, got " + JSON.stringify(icons));
        page.destroy();
    }

    function test_control_center_page_has_both_toggle_lists() {
        const page = testCase.loadPage("ControlCenterConfig.qml");
        verify(testCase.hasSection(page, "Control Center"), "Control Center page must have a Control Center section");
        verify(testCase.hasSection(page, "Action Center toggles"), "Control Center page must render action center toggles");
        page.destroy();
    }

    function test_spotlight_page_has_spotlight_section() {
        const page = testCase.loadPage("SpotlightConfig.qml");
        verify(testCase.hasSection(page, "Spotlight"), "Spotlight page must have a Spotlight section");
        page.destroy();
    }
}
