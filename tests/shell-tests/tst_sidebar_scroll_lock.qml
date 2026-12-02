import QtQuick
import QtTest
import qs.modules.common.widgets

// The right sidebar must not scroll while a section is being dragged: the
// Flickable's interactive binding is what locks it, so drive the real widget
// tree rather than a copy of the binding.
TestCase {
    id: testCase
    name: "SidebarScrollLock"
    when: true

    property var content: null

    function findFirst(obj, type) {
        if (obj === null || obj === undefined) return null;
        if (obj instanceof type) return obj;
        const kids = obj.children || [];
        for (let i = 0; i < kids.length; ++i) {
            const found = findFirst(kids[i], type);
            if (found !== null) return found;
        }
        return null;
    }

    function init() {
        testCase.content = null;
        const component = Qt.createComponent("modules/ii/sidebarRight/SidebarRightContent.qml");
        compare(component.status, Component.Ready,
            "SidebarRightContent failed to load: " + component.errorString());
        testCase.content = component.createObject(null);
        verify(testCase.content !== null, "SidebarRightContent must be created");
    }

    function cleanup() {
        if (testCase.content !== null) {
            testCase.content.destroy();
            testCase.content = null;
        }
    }

    function test_panel_scroll_is_locked_only_while_dragging() {
        const flick = findFirst(testCase.content, Flickable);
        const column = findFirst(testCase.content, ReorderableColumn);
        verify(flick !== null, "the sidebar's Flickable was not found");
        verify(column !== null, "the sidebar's ReorderableColumn was not found");
        verify(flick.interactive, "the panel should scroll when no section is held");

        column.draggingKey = "media";
        compare(column.dragActive, true);
        compare(flick.interactive, false, "the panel must not scroll during a drag");

        column.draggingKey = "";
        compare(column.dragActive, false);
        compare(flick.interactive, true, "scrolling must work again after the drop");
    }
}
