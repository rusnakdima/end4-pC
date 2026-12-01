import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services

TestCase {
    id: testCase
    name: "MongoTasksService"
    when: true

    readonly property string fakeCli: Quickshell.shellPath("../fixtures/mongo_tasks_fake_cli.py")
    property string tempDir: "/tmp/end4pc-shell-tests/mongo-tasks"
    property string mirrorPath: tempDir + "/mirror.json"
    property string savedCli: ""
    property string savedConfig: ""
    property string savedMirror: ""
    property string savedLocalTodo: ""

    function init() {
        savedCli = MongoTasks.cliPath;
        savedConfig = MongoTasks.configFilePath;
        savedMirror = MongoTasks.mirrorFilePath;
        savedLocalTodo = MongoTasks.localTodoPath;

        var proc = Qt.createQmlObject('import QtQuick; import Quickshell.Io; Process {}', testCase);
        proc.command = ["sh", "-c", "rm -f \"$1\"", "sh", mirrorPath];
        proc.running = true;
        tryCompare(proc, "running", false, 5000);

        MongoTasks.cliPath = fakeCli;
        MongoTasks.configFilePath = tempDir + "/config.json";
        MongoTasks.mirrorFilePath = mirrorPath;
        MongoTasks.refresh();
        tryCompare(MongoTasks, "syncing", false, 5000);
    }

    function cleanup() {
        MongoTasks.cliPath = savedCli;
        MongoTasks.configFilePath = savedConfig;
        MongoTasks.mirrorFilePath = savedMirror;
        MongoTasks.localTodoPath = savedLocalTodo;
        MongoTasks.refresh();
        tryCompare(MongoTasks, "syncing", false, 5000);
    }

    function test_service_exposes_snapshot_fields() {
        compare(MongoTasks.connected, true, "fake CLI must report a connected account");
        compare(MongoTasks.lists.length, 1);
        compare(MongoTasks.currentListId, "mongo");
        compare(MongoTasks.currentListTasks.length, 1);
        compare(MongoTasks.error, "");
    }

    function test_login_sync_and_add_route_commands() {
        MongoTasks.login();
        tryCompare(MongoTasks, "syncing", false, 5000);
        compare(MongoTasks.lastCommand, "login");

        MongoTasks.sync();
        tryCompare(MongoTasks, "syncing", false, 5000);
        compare(MongoTasks.lastCommand, "sync");

        MongoTasks.addTask("Milk");
        tryCompare(MongoTasks, "syncing", false, 5000);
        compare(MongoTasks.lastCommand, "add");
        verify(MongoTasks.lastArgs.indexOf("--list-id") >= 0, "add must target a list");
        verify(MongoTasks.lastArgs.indexOf("mongo") >= 0, "add must target the selected list");
        verify(MongoTasks.lastArgs.indexOf("--title") >= 0, "add must carry a title");
        verify(MongoTasks.lastArgs.indexOf("Milk") >= 0, "add must carry the task title");
    }

    function test_select_and_set_done_update_current_list() {
        MongoTasks.selectList("mongo");
        tryCompare(MongoTasks, "syncing", false, 5000);
        compare(MongoTasks.currentListId, "mongo");
        compare(MongoTasks.currentListTasks.length, 1);

        MongoTasks.setDone(0, true);
        tryCompare(MongoTasks, "syncing", false, 5000);
        compare(MongoTasks.lastCommand, "complete");
        verify(MongoTasks.lastArgs.indexOf("--task-id") >= 0, "complete must carry a task id");
        verify(MongoTasks.lastArgs.indexOf("m1") >= 0, "complete must target the selected list's task");
    }

    function test_login_follows_up_with_local_todo_import() {
        MongoTasks.localTodoPath = tempDir + "/todo.json";
        MongoTasks.executionCount = 0;

        MongoTasks.login();
        tryCompare(MongoTasks, "syncing", false, 5000);

        compare(MongoTasks.executionCount, 2, "login must be followed by one sync");
        compare(MongoTasks.lastExecutedCommand, "sync",
            "the follow-up command itself must be a sync");
        verify(MongoTasks.lastExecutedArgs.indexOf("--local-todo") >= 0,
            "follow-up sync must import local tasks");
        verify(MongoTasks.lastExecutedArgs.indexOf(MongoTasks.localTodoPath) >= 0,
            "follow-up sync must carry the configured local todo path");
        compare(MongoTasks.lastCommand, "login",
            "the automatic follow-up must not overwrite the user-requested command");
    }

    function test_sync_routes_local_todo_path() {
        MongoTasks.localTodoPath = tempDir + "/todo.json";

        MongoTasks.sync();
        tryCompare(MongoTasks, "syncing", false, 5000);

        compare(MongoTasks.lastCommand, "sync");
        verify(MongoTasks.lastArgs.indexOf("--local-todo") >= 0, "sync must request local import");
        verify(MongoTasks.lastArgs.indexOf(MongoTasks.localTodoPath) >= 0,
            "sync must carry the configured local todo path");
    }

    function test_import_local_routes_command_and_path() {
        MongoTasks.localTodoPath = tempDir + "/todo.json";

        MongoTasks.importLocal();
        tryCompare(MongoTasks, "syncing", false, 5000);

        compare(MongoTasks.lastCommand, "import-local");
        verify(MongoTasks.lastArgs.indexOf("--local-todo") >= 0,
            "import-local must request local import");
        verify(MongoTasks.lastArgs.indexOf(MongoTasks.localTodoPath) >= 0,
            "import-local must carry the configured local todo path");
    }
}