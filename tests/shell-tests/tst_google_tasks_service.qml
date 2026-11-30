import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services

/**
 * GoogleTasks is a thin QML wrapper around the Python CLI. The fake CLI is
 * deterministic so hosted tests can verify command routing without network
 * access or a Google account.
 */
TestCase {
    id: testCase
    name: "GoogleTasksService"
    when: true

    readonly property string fakeCli: Quickshell.shellPath("../fixtures/google_tasks_fake_cli.py")
        .toString().replace("file://", "")
    readonly property string tempDir: "/tmp/end4pc-shell-tests/google-tasks"
    readonly property string mirrorPath: tempDir + "/mirror.json"

    property string savedCli: ""
    property string savedClient: ""
    property string savedToken: ""
    property string savedMirror: ""

    function init() {
        testCase.savedCli = GoogleTasks.cliPath;
        testCase.savedClient = GoogleTasks.clientFilePath;
        testCase.savedToken = GoogleTasks.tokenFilePath;
        testCase.savedMirror = GoogleTasks.mirrorFilePath;

        seedProc.command = ["sh", "-c", "mkdir -p \"$1\" && rm -f \"$2\"",
            "seed", testCase.tempDir, testCase.mirrorPath];
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);

        GoogleTasks.cliPath = testCase.fakeCli;
        GoogleTasks.clientFilePath = testCase.tempDir + "/client.json";
        GoogleTasks.tokenFilePath = testCase.tempDir + "/token.json";
        GoogleTasks.mirrorFilePath = testCase.mirrorPath;
        GoogleTasks.refresh();
        tryCompare(GoogleTasks, "syncing", false, 5000);
    }

    function cleanup() {
        tryCompare(GoogleTasks, "syncing", false, 5000);
        GoogleTasks.cliPath = testCase.savedCli;
        GoogleTasks.clientFilePath = testCase.savedClient;
        GoogleTasks.tokenFilePath = testCase.savedToken;
        GoogleTasks.mirrorFilePath = testCase.savedMirror;
    }

    Process {
        id: seedProc
    }

    function waitForIdle() {
        tryCompare(GoogleTasks, "syncing", false, 5000);
    }

    function test_service_exposes_snapshot_fields() {
        verify(GoogleTasks.connected, "fake CLI must report a connected account");
        compare(GoogleTasks.lists.length, 2);
        compare(GoogleTasks.currentListId, "l1");
        compare(GoogleTasks.currentListTasks.length, 1);
        compare(GoogleTasks.error, "");
    }

    function test_login_sync_and_add_route_commands() {
        GoogleTasks.login();
        waitForIdle();
        compare(GoogleTasks.lastCommand, "login");

        GoogleTasks.sync();
        waitForIdle();
        compare(GoogleTasks.lastCommand, "sync");

        GoogleTasks.addTask("Milk");
        waitForIdle();
        compare(GoogleTasks.lastCommand, "add");
        verify(GoogleTasks.lastArgs.indexOf("--list-id") >= 0, "add must target a list");
        verify(GoogleTasks.lastArgs.indexOf("l1") >= 0, "add must target the selected list");
        verify(GoogleTasks.lastArgs.indexOf("--title") >= 0, "add must carry a title");
        verify(GoogleTasks.lastArgs.indexOf("Milk") >= 0, "add must carry the task title");
    }

    function test_select_and_set_done_update_current_list() {
        GoogleTasks.selectList("l2");
        waitForIdle();
        compare(GoogleTasks.currentListId, "l2");
        compare(GoogleTasks.currentListTasks.length, 1);

        GoogleTasks.setDone(0, true);
        waitForIdle();
        compare(GoogleTasks.lastCommand, "complete");
        verify(GoogleTasks.lastArgs.indexOf("--task-id") >= 0, "complete must carry a task id");
        verify(GoogleTasks.lastArgs.indexOf("t2") >= 0, "complete must target the selected list's task");
    }

    function test_login_follows_up_with_local_todo_import() {
        GoogleTasks.executionCount = 0;
        GoogleTasks.login();
        waitForIdle();
        compare(GoogleTasks.executionCount, 2, "login must be followed by one sync");
        compare(GoogleTasks.lastExecutedCommand, "sync");
        verify(GoogleTasks.lastExecutedArgs.indexOf("--local-todo") >= 0,
            "follow-up sync must import local tasks");
    }

    function test_mutation_does_not_double_sync() {
        GoogleTasks.executionCount = 0;
        GoogleTasks.addTask("Milk");
        waitForIdle();
        compare(GoogleTasks.executionCount, 1,
            "the CLI mutation already syncs; QML must not enqueue a second sync");
    }

    function test_pending_count_uses_queue_length() {
        GoogleTasks.applyOutput(
            '{"ok":true,"connected":true,"error":"","lists":[],"currentListId":"","tasks":[],'
            + '"pending":[{"type":"add"},{"type":"delete"}]}'
        );
        compare(GoogleTasks.pending, 2, "pending must reflect queued operations");
    }
}
