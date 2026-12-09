import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "HotspotSettingsPage"
    when: true

    property var page: null
    property string savedSsid: ""
    property string savedPassphrase: ""
    property int savedChannel: 0

    function init() {
        testCase.savedSsid = Config.options.hotspot.ssid;
        testCase.savedPassphrase = Config.options.hotspot.passphrase;
        testCase.savedChannel = Config.options.hotspot.channel;
        const component = Qt.createComponent("modules/ii/settings/pages/HotspotConfig.qml");
        compare(component.status, Component.Ready,
            "Hotspot page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Hotspot page failed to instantiate");
    }

    function cleanup() {
        Config.options.hotspot.ssid = testCase.savedSsid;
        Config.options.hotspot.passphrase = testCase.savedPassphrase;
        Config.options.hotspot.channel = testCase.savedChannel;
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;
    }

    function test_page_has_power_status_configuration_and_clients() {
        verify(testCase.page.hotspotSectionItem !== null, "power section missing");
        verify(testCase.page.statusSectionItem !== null, "status section missing");
        verify(testCase.page.configSectionItem !== null, "configuration section missing");
        verify(testCase.page.clientSectionItem !== null, "client section missing");
    }

    function test_power_switch_is_bound_to_the_hotspot_service() {
        const toggle = testCase.page.enabledSwitchItem;
        verify(toggle !== null, "hotspot switch missing");
        compare(toggle.checked, Hotspot.active);
    }

    function test_fields_edit_the_hotspot_config() {
        testCase.page.ssidFieldItem.text = "Test AP";
        compare(Config.options.hotspot.ssid, "Test AP");

        testCase.page.passphraseFieldItem.text = "password123";
        compare(Config.options.hotspot.passphrase, "password123");
    }

    function test_band_selection_sets_a_valid_channel() {
        testCase.page.selectBand("2.4");
        compare(testCase.page.band, "2.4");
        compare(Config.options.hotspot.channel, 6);

        testCase.page.selectBand("5");
        compare(testCase.page.band, "5");
        compare(Config.options.hotspot.channel, 48);

        testCase.page.selectBand("auto");
        compare(testCase.page.band, "auto");
        compare(Config.options.hotspot.channel, 0);
    }

    function test_password_eye_toggles_visibility() {
        const field = testCase.page.passphraseFieldItem;
        verify(field.visibilityButton !== null, "the password field has no eye button");
        compare(field.revealed, false);
        field.visibilityButton.clicked();
        compare(field.revealed, true);
        field.visibilityButton.clicked();
        compare(field.revealed, false);
    }

    function test_actions_are_exposed() {
        verify(typeof testCase.page.startHotspot === "function", "start action missing");
        verify(typeof testCase.page.stopHotspot === "function", "stop action missing");
        verify(typeof testCase.page.toggleHotspot === "function", "toggle action missing");
    }
}
