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
