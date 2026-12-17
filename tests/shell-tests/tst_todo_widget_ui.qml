import QtQuick
import QtTest
import qs.services

TestCase {
    id: testCase
    name: "TodoWidgetUi"
    when: true

    property var savedBackend: null
    property var savedSecondaryBackend: null
    property var widget: null
    property var fakeBackend: null

    function makeFakeBackend() {
        return Qt.createQmlObject(`
            import QtQuick
            QtObject {
                id: fake
                property bool connected: true
                property var lists: [
                    { id: "l1", title: "List 1" },
                    { id: "l2", title: "List 2" }
                ]
                property string currentListId: "l1"
                property var currentListTasks: [
                    { content: "Milk", done: false, listId: "l1" }
                ]
                property string lastSelectList: ""
                function selectList(id) { fake.lastSelectList = id; fake.currentListId = id }
                function sync() {}
                function addTask(content) {}
                function setDone(index, done) {}
                function deleteTask(index) {}
            }
        `, testCase, "fakeTodoBackend");
    }

    function init() {
        savedBackend = Todo.backend
        savedSecondaryBackend = Todo.secondaryBackend
        fakeBackend = makeFakeBackend()
        Todo.backend = fakeBackend
    }

    function cleanup() {
        if (widget !== null) {
            widget.destroy()
            widget = null
        }
        Todo.backend = savedBackend
        Todo.secondaryBackend = savedSecondaryBackend
        fakeBackend.destroy()
    }

    function loadWidget() {
        var component = Qt.createComponent("modules/ii/sidebarRight/todo/GoogleTasksAccountRow.qml")
        compare(component.status, Component.Ready, "GoogleTasksAccountRow component must load: " + component.errorString())
        widget = component.createObject(null)
        verify(widget !== null, "GoogleTasksAccountRow must be created")
    }

    function test_list_selector_has_two_entries_and_changes_list() {
        loadWidget()
        var combo = widget.googleTasksListComboItem
        verify(combo !== undefined, "list selector alias must exist")
        compare(combo.count, 2)
        combo.currentIndex = 1
        compare(fakeBackend.lastSelectList, "l2")
    }

    function test_status_label_uses_connected_state() {
        loadWidget()
        var label = widget.googleTasksStatusLabelItem
        verify(label !== undefined, "status label alias must exist")
        compare(label.visible, true)
        verify(String(label.text).indexOf("Google Tasks") >= 0)
        verify(String(label.text).indexOf("not connected") === -1, "connected backend must not show a disconnected label")
        compare(widget.googleTasksSyncButtonItem.visible, true, "sync button must be visible when connected")
        compare(widget.googleTasksLoginButtonItem.buttonText, "Sign out")
    }

    // Sibling components in the same directory are not implicitly importable
    // when the shell maps files through its own URL scheme; each file that
    // uses them needs an explicit directory import or the widget silently
    // fails to load (the panel then renders empty).
    function test_todo_widget_component_loads() {
        var component = Qt.createComponent("modules/ii/sidebarRight/todo/TodoWidget.qml");
        compare(component.status, Component.Ready,
            "TodoWidget must load: " + component.errorString());
    }

    function test_connection_badge_follows_active_backend() {
        Todo.backend = null
        Todo.secondaryBackend = null
        // Importing the folder (instead of loading TodoWidget.qml by path)
        // makes sibling QML types such as TaskList resolvable in the harness.
        widget = Qt.createQmlObject(`
            import QtQuick
            import "modules/ii/sidebarRight/todo" as TodoWidgets
            TodoWidgets.TodoWidget {}
        `, testCase, "todoWidgetUnderTest")
        verify(widget !== null, "TodoWidget must be created")
        if (widget === null) return

        var badge = widget.todoConnectionBadgeItem
        verify(badge !== undefined, "todoConnectionBadgeItem alias must exist")
        if (badge === undefined) return

        compare(badge.text, "Not connected", "disconnected badge must read exactly 'Not connected'")

        Todo.backend = fakeBackend
        verify(String(badge.text).indexOf("Google Tasks") >= 0, "primary backend name must appear in badge: " + badge.text)
        verify(String(badge.text).indexOf("Not connected") === -1, "connected badge must not read 'Not connected'")

        Todo.backend = null
        Todo.secondaryBackend = fakeBackend
        verify(String(badge.text).indexOf("MongoDB") >= 0, "secondary backend name must appear in badge: " + badge.text)
        verify(String(badge.text).indexOf("Not connected") === -1, "connected badge must not read 'Not connected'")
    }
}
