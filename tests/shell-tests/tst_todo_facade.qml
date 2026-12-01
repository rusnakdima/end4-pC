import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services

/**
 * Todo keeps the existing local JSON behaviour when disconnected and becomes
 * a facade over GoogleTasks when a remote backend is connected.
 */
TestCase {
    id: testCase
    name: "TodoFacade"
    when: true

    readonly property string tempDir: "/tmp/end4pc-shell-tests/todo-facade"
    readonly property string localTodoPath: tempDir + "/todo.json"

    property string savedFilePath: ""
    property var savedBackend: null
    property var savedSecondaryBackend: null

    QtObject {
        id: fakeBackend
        property bool connected: true
        property var lists: [{ id: "l1", title: "List 1" }]
        property string currentListId: "l1"
        property var currentListTasks: [
            { googleId: "g1", content: "Remote one", done: false },
            { googleId: "g2", content: "Remote two", done: true }
        ]
        property string lastCall: ""
        property string lastArg: ""

        function addTask(title) { lastCall = "addTask"; lastArg = title; }
        function setDone(index, done) { lastCall = done ? "setDone" : "setUnfinished"; lastArg = String(index); }
        function deleteTask(index) { lastCall = "deleteTask"; lastArg = String(index); }
        function selectList(id) { lastCall = "selectList"; lastArg = id; }
        function sync() { lastCall = "sync"; }
        function login() { lastCall = "login"; }
        function logout() { lastCall = "logout"; }
        function refresh() { lastCall = "refresh"; }
    }

    QtObject {
        id: fakeSecondaryBackend
        property bool connected: false
        property var lists: [{ id: "m1", title: "Mongo List" }]
        property string currentListId: "m1"
        property var currentListTasks: []
        property string lastCall: ""
        property string lastArg: ""

        function addTask(title) { lastCall = "addTask"; lastArg = title; }
        function setDone(index, done) { lastCall = done ? "setDone" : "setUnfinished"; lastArg = String(index); }
        function deleteTask(index) { lastCall = "deleteTask"; lastArg = String(index); }
        function selectList(id) { lastCall = "selectList"; lastArg = id; }
        function sync() { lastCall = "sync"; }
        function login() { lastCall = "login"; }
        function logout() { lastCall = "logout"; }
        function refresh() { lastCall = "refresh"; }
    }

    Process {
        id: seedProc
    }

    function init() {
        testCase.savedFilePath = Todo.filePath;
        testCase.savedBackend = Todo.backend;
        testCase.savedSecondaryBackend = Todo.secondaryBackend;

        seedProc.command = ["sh", "-c", "mkdir -p \"$1\" && printf '%s' '[{\"content\":\"Local one\",\"done\":false}]' > \"$2\"",
            "seed", testCase.tempDir, testCase.localTodoPath];
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);

        Todo.filePath = testCase.localTodoPath;
        Todo.backend = fakeBackend;
        Todo.secondaryBackend = null;
        fakeBackend.connected = true;
        fakeBackend.currentListTasks = [
            { googleId: "g1", content: "Remote one", done: false },
            { googleId: "g2", content: "Remote two", done: true }
        ];
        fakeBackend.lastCall = "";
        wait(50);
    }

    function cleanup() {
        Todo.filePath = testCase.savedFilePath;
        Todo.backend = testCase.savedBackend;
        Todo.secondaryBackend = testCase.savedSecondaryBackend;
        Todo.refresh();
        wait(50);
    }

    function waitForLocalList() {
        tryVerify(function() { return Todo.list.length === 1 && Todo.list[0].content === "Local one"; }, 5000);
    }

    function test_connected_backend_drives_list() {
        compare(Todo.list.length, 2);
        compare(Todo.list[0].content, "Remote one");
        compare(Todo.list[0].done, false);
        compare(Todo.list[1].content, "Remote two");
        compare(Todo.list[1].done, true);
    }

    function test_mutations_route_to_backend_when_connected() {
        Todo.addTask("Remote three");
        compare(fakeBackend.lastCall, "addTask");
        compare(fakeBackend.lastArg, "Remote three");

        Todo.markDone(0);
        compare(fakeBackend.lastCall, "setDone");
        compare(fakeBackend.lastArg, "0");

        Todo.deleteItem(1);
        compare(fakeBackend.lastCall, "deleteTask");
        compare(fakeBackend.lastArg, "1");
    }

    function test_disconnected_backend_keeps_local_json() {
        fakeBackend.connected = false;
        Todo.refresh();
        waitForLocalList();

        Todo.addTask("Local two");
        tryVerify(function() { return Todo.list.length === 2 && Todo.list[1].content === "Local two"; }, 5000);
        compare(Todo.list[0].content, "Local one");
    }

    function test_google_backend_takes_priority_over_secondary() {
        Todo.backend = fakeBackend;
        Todo.secondaryBackend = fakeSecondaryBackend;
        fakeBackend.connected = true;
        fakeSecondaryBackend.connected = true;
        fakeBackend.currentListTasks = [
            { googleId: "g1", content: "Google one", done: false }
        ];
        fakeSecondaryBackend.currentListTasks = [
            { googleId: "m1", content: "Mongo one", done: false }
        ];
        fakeBackend.lastCall = "";
        fakeSecondaryBackend.lastCall = "";
        Todo.refresh();
        wait(50);

        compare(Todo.list.length, 1);
        compare(Todo.list[0].content, "Google one");

        Todo.addTask("Google new");
        compare(fakeBackend.lastCall, "addTask");
        compare(fakeBackend.lastArg, "Google new");
        compare(fakeSecondaryBackend.lastCall, "");
    }

    function test_secondary_backend_is_used_when_primary_disconnected() {
        Todo.backend = fakeBackend;
        Todo.secondaryBackend = fakeSecondaryBackend;
        fakeBackend.connected = false;
        fakeSecondaryBackend.connected = true;
        fakeSecondaryBackend.currentListTasks = [
            { googleId: "m1", content: "Mongo one", done: false }
        ];
        fakeSecondaryBackend.lastCall = "";
        Todo.refresh();
        tryVerify(function() { return Todo.list.length === 1 && Todo.list[0].content === "Mongo one"; }, 5000);

        Todo.addTask("Mongo new");
        compare(fakeSecondaryBackend.lastCall, "addTask");
        compare(fakeSecondaryBackend.lastArg, "Mongo new");
        compare(fakeBackend.lastCall, "");
    }

    function test_no_duplicate_writes_when_both_backends_connected() {
        Todo.backend = fakeBackend;
        Todo.secondaryBackend = fakeSecondaryBackend;
        fakeBackend.connected = true;
        fakeSecondaryBackend.connected = true;
        fakeBackend.lastCall = "";
        fakeSecondaryBackend.lastCall = "";

        Todo.addTask("Once");
        compare(fakeBackend.lastCall, "addTask");
        compare(fakeBackend.lastArg, "Once");
        compare(fakeSecondaryBackend.lastCall, "");
    }

}
