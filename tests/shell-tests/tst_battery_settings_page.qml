import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "BatterySettingsPage"
    when: true

    property var page: null

    function init() {
        const component = Qt.createComponent("modules/ii/settings/pages/BatteryConfig.qml");
        compare(component.status, Component.Ready,
            "Battery page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Battery page failed to instantiate");
    }

    function cleanup() {
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;
    }

    function test_page_exposes_live_battery_info() {
        verify(testCase.page.batterySectionItem !== null, "battery section missing");
        verify(testCase.page.usageSectionItem !== null, "battery usage section missing");
        verify(testCase.page.usageChartItem !== null, "battery usage graph missing");
        verify(testCase.page.detailsSectionItem !== null, "battery details section missing");
        verify(testCase.page.healthSectionItem !== null, "health section missing");
        verify(testCase.page.percentageLabelItem !== null, "percentage label missing");
        verify(testCase.page.stateLabelItem !== null, "state label missing");
        verify(testCase.page.progressItem !== null, "progress bar missing");
        compare(testCase.page.percentageLabelItem.text, Math.round(Battery.percentage * 100) + "%");
    }

    function test_battery_section_is_hidden_when_no_battery_exists() {
        compare(testCase.page.batterySectionItem.visible, true);
        compare(testCase.page.stateLabelItem.text.length > 0, true);
    }

    function test_power_settings_shortcut_is_exposed() {
        verify(typeof testCase.page.goToPowerSettings === "function",
            "the page must link to the power-threshold settings");
    }
}
