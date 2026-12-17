pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services
import Quickshell;
import Quickshell.Io;
import QtQuick;

/**
 * To-do facade. items are objects with "content" and "done" properties.
 * When the injected backend is connected, Google Tasks is the source of
 * truth. Otherwise the original local JSON file is used.
 */
Singleton {
    id: root
    property var filePath: Directories.todoPath
    property var backend: GoogleTasks
    property var secondaryBackend: MongoTasks
    property var list: []

    readonly property var activeBackend: (root.backend !== null && root.backend.connected === true)
        ? root.backend
        : ((root.secondaryBackend !== null && root.secondaryBackend.connected === true)
            ? root.secondaryBackend
            : null)
    readonly property bool connected: root.activeBackend !== null
    readonly property bool remoteMode: root.connected
    readonly property var lists: root.remoteMode && root.activeBackend && root.activeBackend.lists ? root.activeBackend.lists : []
    readonly property string currentListId: root.remoteMode && root.activeBackend && root.activeBackend.currentListId ? root.activeBackend.currentListId : ""

    function updateFromBackend() {
        if (!root.remoteMode) {
            todoFileView.reload();
            return;
        }

        const source = root.activeBackend.currentListTasks || [];
        const mapped = [];
        for (let i = 0; i < source.length; ++i) {
            mapped.push({
                content: source[i].content ?? "",
                done: source[i].done === true
            });
        }
        root.list = mapped;
    }

    function appendLocalItem(item) {
        root.list.push(item)
        // Reassign to trigger onListChanged
        root.list = root.list.slice(0)
        todoFileView.setText(JSON.stringify(root.list))
    }

    function addItem(item) {
        if (root.remoteMode) {
            root.activeBackend.addTask(item.content ?? "");
            return;
        }
        appendLocalItem(item)
    }

    function addTask(desc) {
        if (root.remoteMode) {
            root.activeBackend.addTask(desc);
            return;
        }
        appendLocalItem({
            "content": desc,
            "done": false,
        })
    }

    function setDone(index, done) {
        if (index < 0 || index >= root.list.length)
            return;

        if (root.remoteMode) {
            root.activeBackend.setDone(index, done);
            return;
        }

        root.list[index].done = done
        // Reassign to trigger onListChanged
        root.list = root.list.slice(0)
        todoFileView.setText(JSON.stringify(root.list))
    }

    function markDone(index) {
        root.setDone(index, true)
    }

    function markUnfinished(index) {
        root.setDone(index, false)
    }

    function deleteItem(index) {
        if (index < 0 || index >= root.list.length)
            return;

        if (root.remoteMode) {
            root.activeBackend.deleteTask(index);
            return;
        }

        root.list.splice(index, 1)
        // Reassign to trigger onListChanged
        root.list = root.list.slice(0)
        todoFileView.setText(JSON.stringify(root.list))
    }

    function selectList(id) {
        if (root.activeBackend && root.activeBackend.selectList)
            root.activeBackend.selectList(id);
    }

    function syncRemote() {
        if (root.backend && root.backend.sync)
            root.backend.sync();
    }

    function syncSecondary() {
        if (root.secondaryBackend && root.secondaryBackend.sync)
            root.secondaryBackend.sync();
    }

    function loginRemote() {
        if (root.backend && root.backend.login)
            root.backend.login();
    }

    function logoutRemote() {
        if (root.backend && root.backend.logout)
            root.backend.logout();
    }

    function loginSecondary() {
        if (root.secondaryBackend && root.secondaryBackend.login)
            root.secondaryBackend.login();
    }

    function loginSecondaryLocal(host, port, database, collection) {
        if (root.secondaryBackend && root.secondaryBackend.loginLocal)
            root.secondaryBackend.loginLocal(host, port, database, collection);
    }

    function logoutSecondary() {
        if (root.secondaryBackend && root.secondaryBackend.logout)
            root.secondaryBackend.logout();
    }

    function refresh() {
        if (root.remoteMode) {
            if (root.activeBackend.sync)
                root.activeBackend.sync();
            else
                root.updateFromBackend();
            return;
        }
        todoFileView.reload()
    }

    Component.onCompleted: {
        refresh()
    }

    onBackendChanged: root.updateFromBackend()
    onSecondaryBackendChanged: root.updateFromBackend()
    onActiveBackendChanged: root.updateFromBackend()

    Connections {
        target: root.backend
        function onConnectedChanged() { root.updateFromBackend() }
        function onCurrentListTasksChanged() { root.updateFromBackend() }
        function onCurrentListIdChanged() { root.updateFromBackend() }
    }

    Connections {
        target: root.secondaryBackend
        function onConnectedChanged() { root.updateFromBackend() }
        function onCurrentListTasksChanged() { root.updateFromBackend() }
        function onCurrentListIdChanged() { root.updateFromBackend() }
    }

    FileView {
        id: todoFileView
        path: Qt.resolvedUrl(root.filePath)
        onLoaded: {
            if (root.remoteMode)
                return;
            const fileContents = todoFileView.text()
            root.list = JSON.parse(fileContents)
        }
        onLoadFailed: (error) => {
            if(error == FileViewError.FileNotFound) {
                console.log("[To Do] File not found, creating new file.")
                root.list = []
                todoFileView.setText(JSON.stringify(root.list))
            } else {
                console.log("[To Do] Error loading file: " + error)
            }
        }
    }
}
