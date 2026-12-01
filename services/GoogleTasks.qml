pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/**
 * Thin QML wrapper around the Google Tasks CLI. The CLI owns OAuth, token
 * refresh, and the Tasks REST calls; this service only routes commands and
 * exposes the JSON snapshot it prints.
 */
Singleton {
    id: root

    property string cliPath: FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/tasks/google_tasks_cli.py"))
    property string clientFilePath: FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom/google-tasks/client.json`)
    property string tokenFilePath: FileUtils.trimFileProtocol(`${Directories.state}/user/google-tasks-token.json`)
    property string mirrorFilePath: FileUtils.trimFileProtocol(`${Directories.state}/user/google-tasks.json`)
    property string localTodoPath: FileUtils.trimFileProtocol(Directories.todoPath)

    property bool connected: false
    property bool syncing: false
    property string error: ""

    property var lists: []
    property string currentListId: ""
    property var tasks: []
    property int pending: 0

    readonly property var currentListTasks: root.tasks.filter(task => task.listId === root.currentListId)

    // Only user-requested commands are recorded; automatic post-mutation syncs
    // must not overwrite what the user asked for.
    property string lastCommand: ""
    property var lastArgs: []

    // Execution log for tests and diagnostics; not persisted.
    property int executionCount: 0
    property string lastExecutedCommand: ""
    property var lastExecutedArgs: []

    property var queue: []
    property var active: null

    function enqueue(command, args, record, followup) {
        root.queue.push({
            command: command,
            args: Array.isArray(args) ? args.slice() : [],
            record: !!record,
            followup: !!followup
        });
        root.pump();
    }

    function pump() {
        if (root.syncing || root.queue.length === 0)
            return;

        root.active = root.queue.shift();
        root.syncing = true;
        root.error = "";

        if (root.active.record) {
            root.lastCommand = root.active.command;
            root.lastArgs = root.active.args.slice();
        }

        taskProc.command = ["python3", root.cliPath,
            "--client-file", root.clientFilePath,
            "--token-file", root.tokenFilePath,
            "--mirror-file", root.mirrorFilePath,
            root.active.command].concat(root.active.args);
        taskProc.running = true;
    }

    function applyOutput(text, exitCode) {
        let snapshot = null;
        try {
            snapshot = JSON.parse(text);
        } catch (error) {
            root.error = "Invalid Google Tasks CLI output";
        }

        if (snapshot !== null) {
            root.connected = !!snapshot.connected;
            root.lists = Array.isArray(snapshot.lists) ? snapshot.lists : [];
            root.currentListId = snapshot.currentListId ?? "";
            root.tasks = Array.isArray(snapshot.tasks) ? snapshot.tasks : [];
            root.pending = Array.isArray(snapshot.pending)
                ? snapshot.pending.length
                : Number(snapshot.pending ?? 0);
            root.executionCount += 1;
            root.lastExecutedCommand = String(snapshot.command ?? "");
            root.lastExecutedArgs = Array.isArray(snapshot.args) ? snapshot.args.slice() : [];
            if (snapshot.error)
                root.error = String(snapshot.error);
            else if (snapshot.ok === false)
                root.error = "Google Tasks command failed";
        }

        if (root.error === "" && exitCode !== undefined && exitCode !== 0)
            root.error = `Google Tasks CLI exited with ${exitCode}`;

        const needsFollowup = root.active !== null && root.active.followup && root.error === "";
        root.active = null;
        root.syncing = false;

        if (needsFollowup)
            root.enqueue("sync", ["--local-todo", root.localTodoPath], false, false);
        else
            root.pump();
    }

    function refresh() {
        root.enqueue("status", [], false, false);
    }

    function login() {
        root.enqueue("login", [], true, true);
    }

    function sync() {
        root.enqueue("sync", ["--local-todo", root.localTodoPath], true, false);
    }

    function importLocal() {
        root.enqueue("import-local", ["--local-todo", root.localTodoPath], true, false);
    }

    function selectList(id) {
        root.enqueue("select", ["--list-id", id], true, false);
    }

    function addTask(content) {
        root.enqueue("add", ["--list-id", root.currentListId, "--title", content], true, false);
    }

    function setDone(index, done) {
        const task = root.currentListTasks[index];
        if (task === undefined) {
            root.error = "No task at that index";
            return;
        }
        root.enqueue(done ? "complete" : "uncomplete",
            ["--list-id", root.currentListId, "--task-id", task.googleId], true, false);
    }

    function deleteTask(index) {
        const task = root.currentListTasks[index];
        if (task === undefined) {
            root.error = "No task at that index";
            return;
        }
        root.enqueue("delete",
            ["--list-id", root.currentListId, "--task-id", task.googleId], true, false);
    }

    function logout() {
        root.enqueue("logout", [], true, false);
    }

    Process {
        id: taskProc
        stdout: StdioCollector {
            id: stdoutCollector
        }
        onExited: code => root.applyOutput(stdoutCollector.text, code)
    }

    Component.onCompleted: root.refresh()
}
