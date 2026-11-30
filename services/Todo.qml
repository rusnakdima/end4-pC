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
    property var list: []

    readonly property bool connected: root.remoteMode
    readonly property bool remoteMode: root.backend !== null && root.backend.connected === true
    readonly property var lists: root.remoteMode && root.backend.lists ? root.backend.lists : []
    readonly property string currentListId: root.remoteMode && root.backend.currentListId ? root.backend.currentListId : ""

    function updateFromBackend() {
        if (!root.remoteMode) {
            todoFileView.reload();
            return;
        }

        const source = root.backend.currentListTasks || [];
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
            root.backend.addTask(item.content ?? "");
            return;
        }
        appendLocalItem(item)
    }

    function addTask(desc) {
        if (root.remoteMode) {
            root.backend.addTask(desc);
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
            root.backend.setDone(index, done);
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
            root.backend.deleteTask(index);
            return;
        }

        root.list.splice(index, 1)
        // Reassign to trigger onListChanged
        root.list = root.list.slice(0)
        todoFileView.setText(JSON.stringify(root.list))
    }

    function selectList(id) {
        if (root.backend && root.backend.selectList)
            root.backend.selectList(id);
    }

    function syncRemote() {
        if (root.backend && root.backend.sync)
            root.backend.sync();
    }

    function loginRemote() {
        if (root.backend && root.backend.login)
            root.backend.login();
    }

    function logoutRemote() {
        if (root.backend && root.backend.logout)
            root.backend.logout();
    }

    function refresh() {
        if (root.remoteMode) {
            if (root.backend.sync)
                root.backend.sync();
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

    Connections {
        target: root.backend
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
