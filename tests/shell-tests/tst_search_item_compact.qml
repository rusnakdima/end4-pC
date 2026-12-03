import QtQuick
import QtTest
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets

TestCase {
    id: testCase
    name: "SearchItemCompact"
    when: true

    function createResult(actions) {
        const component = Qt.createComponent("modules/common/models/LauncherSearchResult.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        return component.createObject(testCase, {
            type: "App",
            name: "Test app",
            verb: "Open",
            actions: actions
        });
    }

    function createRow(entry) {
        const component = Qt.createComponent("modules/ii/overview/SearchItem.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        return component.createObject(testCase, { entry: entry, query: "" });
    }

    function findInlineControl(item) {
        for (const child of item.children) {
            if (child.hasControl !== undefined && child.control !== undefined) return child;
            const nested = findInlineControl(child);
            if (nested !== null) return nested;
        }
        return null;
    }

    function createResultWithControl(control) {
        const component = Qt.createComponent("modules/common/models/LauncherSearchResult.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        return component.createObject(testCase, {
            type: "Settings", name: "Test setting", verb: "Go", control: control
        });
    }

    function test_switch_control_is_visible_but_select_with_six_options_is_not() {
        const toggle = createResultWithControl({ type: "switch", get: () => false, set: value => {} });
        const switchRow = createRow(toggle);
        const switchControl = findInlineControl(switchRow);
        verify(switchControl !== null, "inline control must be present");
        verify(switchControl.hasControl, "switch must be shown");
        verify(switchRow.hasControl, "row must expose the control gate");
        switchRow.destroy();
        toggle.destroy();

        const options = ["a", "b", "c", "d", "e", "f"].map(value => ({ displayName: value, value: value }));
        const select = createResultWithControl({ type: "select", options: options, get: () => "a", set: value => {} });
        const selectRow = createRow(select);
        const selectControl = findInlineControl(selectRow);
        verify(selectControl !== null, "inline control must be present");
        verify(!selectControl.hasControl, "a select with six options must stay hidden");
        verify(!selectRow.hasControl, "row gate must follow the shared component");
        selectRow.destroy();
        select.destroy();
    }

    function test_plain_result_row_is_compact() {
        const entry = createResult([]);
        const row = createRow(entry);
        verify(row !== null);
        verify(row.implicitHeight <= 40, "plain row too tall: " + row.implicitHeight);
        row.destroy();
        entry.destroy();
    }

    function test_result_with_actions_is_compact() {
        const action = createResult([]);
        action.name = "Open window";
        const entry = createResult([action]);
        const row = createRow(entry);
        verify(row !== null);
        verify(row.implicitHeight <= 40, "row with actions too tall: " + row.implicitHeight);
        row.destroy();
        entry.destroy();
        action.destroy();
    }

    function test_media_result_has_no_reserved_preview_space() {
        const entry = createResult([]);
        entry.type = "Image";
        entry.rawValue = "/tmp/sample.png";
        const row = createRow(entry);
        verify(row !== null);
        verify(row.implicitHeight <= 40, "media row reserves preview space: " + row.implicitHeight);
        row.destroy();
        entry.destroy();
    }
}
