import QtQuick
import QtTest
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets

TestCase {
    id: testCase
    name: "SearchAppContextMenu"
    when: true

    QtObject {
        id: menuStub
        property var lastButton: null
        property string lastAppId: ""
        function open(button, appId) {
            menuStub.lastButton = button;
            menuStub.lastAppId = appId;
        }
    }

    function createResult() {
        const component = Qt.createComponent("modules/common/models/LauncherSearchResult.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        return component.createObject(testCase, {
            type: "App", name: "Kitty", id: "org.kde.kitty", verb: "Open"
        });
    }

    function createRow(entry) {
        const component = Qt.createComponent("modules/ii/overview/SearchItem.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        return component.createObject(testCase, { entry: entry, query: "" });
    }

    function test_right_click_opens_menu_for_app_result() {
        const entry = createResult();
        const row = createRow(entry);
        row.contextMenu = menuStub;
        row.altAction();
        compare(menuStub.lastButton, row);
        compare(menuStub.lastAppId, "org.kde.kitty");
        row.destroy();
        entry.destroy();
    }

    function test_non_app_result_does_not_open_menu() {
        const entry = createResult();
        entry.id = "";
        const row = createRow(entry);
        row.contextMenu = menuStub;
        menuStub.lastAppId = "";
        row.altAction();
        compare(menuStub.lastAppId, "");
        row.destroy();
        entry.destroy();
    }

    function test_launch_dispatcher_targets_requested_workspace() {
        const component = Qt.createComponent("modules/common/widgets/DockContextMenu.qml");
        tryCompare(component, "status", Component.Ready, 3000);
        const menu = component.createObject(testCase);
        menu.desktopEntry = { execString: "kitty --single-instance %U", actions: [] };
        const dispatcher = menu.buildOpenInWorkspaceDispatcher(3);
        compare(dispatcher, 'hl.dsp.exec_cmd("kitty --single-instance", { workspace = "3 silent" })');
        menu.destroy();
    }
}
