import QtQuick
import QtTest
import qs.services

TestCase {
    id: testCase
    name: "MongoWidgetUi"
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
                    { id: "m1", title: "Mongo List 1" },
                    { id: "m2", title: "Mongo List 2" }
                ]
                property string currentListId: "m1"
                property string lastSelectList: ""
                property var lastLocalArgs: []
                function selectList(id) { fake.lastSelectList = id; fake.currentListId = id }
                function sync() {}
                function login() {}
                function loginLocal(h, p, d, c) { fake.lastLocalArgs = [h, p, d, c] }
                function logout() {}
            }
        `, testCase, "fakeMongoBackend");
    }

    function init() {
        savedBackend = Todo.backend;
        savedSecondaryBackend = Todo.secondaryBackend;
        fakeBackend = makeFakeBackend();
        Todo.backend = null;
        Todo.secondaryBackend = fakeBackend;
        fakeBackend.connected = true;
    }

    function cleanup() {
        if (widget !== null) {
            widget.destroy();
            widget = null;
        }
        Todo.backend = savedBackend;
        Todo.secondaryBackend = savedSecondaryBackend;
        fakeBackend.destroy();
    }

    function loadWidget() {
        var component = Qt.createComponent("modules/ii/sidebarRight/todo/MongoTasksAccountRow.qml");
        compare(component.status, Component.Ready, "MongoTasksAccountRow component must load: " + component.errorString());
        widget = component.createObject(null);
        verify(widget !== null, "MongoTasksAccountRow must be created");
    }

    function test_list_selector_has_two_entries_and_changes_list() {
        loadWidget();
        var combo = widget.mongoTasksListComboItem;
        verify(combo !== undefined, "list selector alias must exist");
        compare(combo.count, 2);
        combo.currentIndex = 1;
        compare(fakeBackend.lastSelectList, "m2");
    }

    function test_status_label_uses_connected_state() {
        loadWidget();
        var label = widget.mongoTasksStatusLabelItem;
        verify(label !== undefined, "status label alias must exist");
        compare(label.visible, true);
        verify(String(label.text).indexOf("MongoDB") >= 0);
        verify(String(label.text).indexOf("not connected") === -1, "connected backend must not show a disconnected label");
        compare(widget.mongoTasksDisconnectButton.visible, true, "disconnect button must be visible when connected");
    }

    function test_local_button_opens_form_and_connects() {
        fakeBackend.connected = false;
        loadWidget();
        compare(widget.mongoTasksLocalButton.visible, true, "local button must show while disconnected");
        widget.mongoTasksLocalButton.clicked();
        compare(widget.showLocalDialog, true, "local form must open");
        compare(widget.mongoTasksLocalHostField.text, "127.0.0.1");
        compare(widget.mongoTasksLocalPortField.text, "27017");
        compare(widget.mongoTasksLocalDatabaseField.text, "end4pc");
        compare(widget.mongoTasksLocalCollectionField.text, "tasks");
        widget.mongoTasksLocalHostField.text = "10.0.0.5";
        widget.mongoTasksLocalPortField.text = "27018";
        widget.mongoTasksLocalDatabaseField.text = "tasksdb";
        widget.mongoTasksLocalCollectionField.text = "items";
        widget.mongoTasksLocalConnectButton.clicked();
        compare(fakeBackend.lastLocalArgs.join(","), "10.0.0.5,27018,tasksdb,items");
        compare(widget.showLocalDialog, false, "form must close after connect");
    }
}