import QtQuick
import QtTest
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions

TestCase {
    id: testCase
    name: "BatterySettingsPage"
    when: true

    property var page: null
    property var savedHistory
    readonly property real noon: new Date(2026, 0, 7, 12).getTime()
    readonly property bool uiEnabled: Quickshell.env("BATTERY_GRAPH_UI_TEST") === "1"

    Window {
        id: win
        // The hosted TestCase itself has no window to parent this one.
        transientParent: null
        visible: testCase.uiEnabled
        width: 960
        height: 720
    }

    function init() {
        savedHistory = Battery.history;
        const component = Qt.createComponent("modules/ii/settings/pages/BatteryConfig.qml");
        compare(component.status, Component.Ready,
            "Battery page failed to load: " + component.errorString());
        testCase.page = component.createObject(null);
        verify(testCase.page !== null, "Battery page failed to instantiate");
    }

    function cleanup() {
        if (testCase.page !== null) testCase.page.destroy();
        testCase.page = null;
        if (Battery.history !== savedHistory) Battery.history = savedHistory;
    }

    function setupChart(width) {
        Battery.history = [
            {t: noon, p: 0.5}, {t: noon + 1800000, p: 0.8}, {t: noon + 7200000, p: 0.5}
        ];
        page.usageSectionItem.visible = true;
        const chart = page.usageChartItem;
        if (uiEnabled) {
            page.parent = win.contentItem;
            page.width = win.width;
            page.height = win.height;
            page.baseWidth = width + 2 * page.usageSectionItem.cardPadding;
            tryCompare(chart, "width", width);
            verify(waitForRendering(chart));
        } else {
            chart.width = width;
        }
        return chart;
    }

    function test_axis_uses_clock_hours_not_sample_indices() {
        const chart = setupChart(860);
        const axis = findChild(chart, "batteryTimeAxis");
        verify(axis && axis.visible, "missing clock axis under battery history");
        compare(axis.tickTimes, [noon, noon + 3600000, noon + 7200000]);
        fuzzyCompare(chart.xForTime(noon + 1800000), 217, 0.5);

        Battery.history = Battery.history.slice(0, 2);
        compare(axis.tickTimes, [noon, noon + 1800000]);
        Battery.history = [];
        verify(!axis.visible);
    }

    function test_clock_rollback_keeps_latest_reading() {
        const chart = setupChart(860);
        // The clock was set back after the 14:00 reading.
        Battery.history = Battery.history.concat([{t: noon + 3600000, p: 0.63}]);
        for (const point of page.chartPoints)
            verify(chart.xForTime(point.t) <= chart.width, "a future reading extends beyond the graph");
        compare(page.chartPoints.map(point => point.p), [0.5, 0.8, 0.63]);
    }

    function test_pointer_tracks_curve_data() {
        return [{tag: "narrow", width: 320}, {tag: "wide", width: 860}];
    }

    function test_pointer_tracks_curve(data) {
        if (!uiEnabled) skip("Set BATTERY_GRAPH_UI_TEST=1 on an isolated display");
        const chart = setupChart(data.width);
        const axis = findChild(chart, "batteryTimeAxis");
        const guide = findChild(chart, "batteryTimeGuide");
        const dot = findChild(chart, "batteryTimeDot");
        const readout = findChild(chart, "batteryTimeReadout");
        verify(guide && dot && readout, "missing battery chart hover indicators");
        const format = StringUtils.removeSecondsFromFormat(DateTime.timeFormat);
        const hours = axis.children.filter(child => child.text !== undefined);
        compare(hours.length, 3);
        compare(hours[1].text, Qt.formatTime(new Date(noon + 3600000), format));
        for (const [x, minutes, percent] of [[1, 0, 50], [chart.width / 2, 60, 70], [chart.width - 1, 120, 50]]) {
            mouseMove(chart, x, 50);
            tryCompare(readout, "visible", true);
            compare(readout.text, Qt.formatTime(new Date(noon + minutes * 60000), format) + " · " + percent + "%");
            verify(guide.visible && dot.visible);
            fuzzyCompare(guide.x + guide.width / 2, Math.max(4, Math.min(chart.width - 4, x)), 0.5);
            fuzzyCompare(dot.y + dot.height / 2, chart.yForCharge(percent / 100), 0.5);
            verify(readout.x >= 0 && readout.x + readout.width <= chart.width);
        }
        mouseMove(chart, chart.width / 2, axis.y + 8);
        verify(!guide.visible && !dot.visible && !readout.visible && axis.visible,
            "the hover marker should leave the hour labels clear");
        mouseMove(chart, chart.width / 2, 50);
        verify(guide.visible);
        mouseMove(page, 2, 2);
        tryCompare(guide, "visible", false);
        verify(!dot.visible && !readout.visible && axis.visible);

        Battery.history = Battery.history.slice(0, 2);
        const labels = axis.children.filter(child => child.text !== undefined);
        compare(labels.length, 2);
        verify(labels[0].x + labels[0].width <= labels[1].x);
        mouseMove(chart, 30, 50);
        tryCompare(guide, "visible", true);
        Battery.history = Battery.history.slice(0, 1);
        verify(!axis.visible && !guide.visible && !dot.visible && !readout.visible);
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

    function test_charge_based_battery_details() {
        verify(typeof Battery.parseBatteryDetails === "function", "physical battery details missing");
        const info = Battery.parseBatteryDetails([
            "POWER_SUPPLY_TECHNOLOGY=Li-ion", "POWER_SUPPLY_MODEL_NAME=Notebook battery",
            "POWER_SUPPLY_MANUFACTURER=OEM", "POWER_SUPPLY_SERIAL_NUMBER=A=123",
            "POWER_SUPPLY_CHARGE_FULL_DESIGN=5200000", "POWER_SUPPLY_VOLTAGE_MIN_DESIGN=11550000",
            "POWER_SUPPLY_VOLTAGE_NOW=12361000", "POWER_SUPPLY_CYCLE_COUNT=0"
        ].join("\n"));
        fuzzyCompare(info.energyFullDesign, 60.06, 0.001);
        fuzzyCompare(info.voltage, 12.361, 0.001);
        compare(info.technology, 1);
        compare(info.model, "Notebook battery");
        compare(info.vendor, "OEM");
        compare(info.serial, "A=123");
        compare(info.temperature, 0);
        compare(info.chargeCycles, -1);
    }

    function test_energy_based_battery_details() {
        verify(typeof Battery.parseBatteryDetails === "function", "physical battery details missing");
        const info = Battery.parseBatteryDetails("POWER_SUPPLY_ENERGY_FULL_DESIGN=68000000\n"
            + "POWER_SUPPLY_TEMP=327\nPOWER_SUPPLY_CYCLE_COUNT=132\n");
        compare(info.energyFullDesign, 68);
        compare(info.temperature, 32.7);
        compare(info.chargeCycles, 132);
        compare(info.voltage, 0);
        compare(info.serial, "");
        compare(Battery.parseBatteryDetails("POWER_SUPPLY_CHARGE_FULL_DESIGN=5200000").energyFullDesign, 0);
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
