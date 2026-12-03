pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    property string configPath: Directories.userOverridePath
    property string backupDir: `${FileUtils.trimFileProtocol(Directories.config)}/settings-backups`

    signal backupsChanged()
    signal backupCreated(string path)
    signal backupFailed(string path)
    signal backupRestored(string path)
    signal resetDone()

    property string lastBackupPath: ""
    property var pendingBackupCallback: null
    // Which completion-aware operation owns backupProcess right now.
    property string pendingAction: ""
    property string pendingRestorePath: ""
    property var backupPaths: []

    Component.onCompleted: root.refreshBackupList()
    onBackupDirChanged: root.refreshBackupList()

    function ensureBackupDir() {
        Quickshell.execDetached(["mkdir", "-p", root.backupDir]);
    }

    // FolderListModel keeps the folder it saw at construction even when the
    // path changes later, so the backup list is refreshed from disk instead.
    function refreshBackupList() {
        listProcess.command = [
            "bash", "-c", 'mkdir -p "$0" && find "$0" -maxdepth 1 -type f -name "*.json" -print 2>/dev/null',
            root.backupDir
        ];
        listProcess.running = true;
    }

    function listBackups() {
        return root.backupPaths.slice().sort().reverse();
    }

    Process {
        id: listProcess
        stdout: StdioCollector {
            onStreamFinished: {
                root.backupPaths = this.text.split("\n")
                    .filter(line => line.length > 0)
                    .map(path => FileUtils.trimFileProtocol(path));
                root.backupsChanged();
            }
        }
        onExited: {}
    }

    function exportBackup(label) {
        return root.exportBackupThen(label, null);
    }

    /* Backup first, then run `callback` only after cp has actually finished.
     * Config writes are debounced, so a detached cp could otherwise snapshot
     * the post-reset file and leave the user with no way back. Every success
     * signal below is emitted only after the Process exits with code 0; a
     * failed copy must never be reported as a completed backup/restore. */
    function exportBackupThen(label, callback) {
        root.ensureBackupDir();
        const safeLabel = String(label ?? "manual").replace(/[^a-zA-Z0-9_-]/g, "-");
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        root.lastBackupPath = `${root.backupDir}/${stamp}-${safeLabel}.json`;
        root.pendingBackupCallback = callback ?? null;
        root.pendingAction = "backup";
        // mkdir and cp share one shell so the backup dir exists before cp runs.
        backupProcess.exec([
            "bash", "-c", 'mkdir -p "$(dirname "$1")" && cp "$0" "$1"',
            root.configPath, root.lastBackupPath
        ]);
        return true;
    }

    Process {
        id: backupProcess
        onExited: (exitCode) => {
            const action = root.pendingAction;
            const done = root.lastBackupPath;
            const restored = root.pendingRestorePath;
            const callback = root.pendingBackupCallback;
            root.pendingAction = "";
            root.pendingRestorePath = "";
            root.pendingBackupCallback = null;
            if (exitCode !== 0) {
                root.backupFailed(done);
                return;
            }
            root.backupCreated(done);
            root.refreshBackupList();
            if (action === "backup") {
                if (callback) callback();
            } else if (action === "import") {
                root.backupRestored(restored);
            } else if (action === "reset") {
                root.resetDone();
            }
        }
    }

    function importBackup(path, confirm) {
        if (confirm !== true || !path || path.length === 0) return false;
        root.ensureBackupDir();
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        root.lastBackupPath = `${root.backupDir}/${stamp}-before-import.json`;
        root.pendingRestorePath = path;
        root.pendingAction = "import";
        backupProcess.exec([
            "bash", "-c", 'mkdir -p "$(dirname "$1")" && cp "$0" "$1" && cp "$2" "$0"',
            root.configPath, root.lastBackupPath, path
        ]);
        return true;
    }

    function resetToDefaults(confirm) {
        if (confirm !== true) return false;
        root.ensureBackupDir();
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        root.lastBackupPath = `${root.backupDir}/${stamp}-before-reset.json`;
        root.pendingAction = "reset";
        // The user file is a FLAT diff tree: an empty diff is `{}`, never
        // `{"options":{}}`. Both the backup and the write must finish before
        // resetDone is emitted, so the UI cannot race the file on disk.
        backupProcess.exec([
            "bash", "-c",
            "mkdir -p \"$(dirname \"$1\")\" && cp \"$0\" \"$1\" && printf '%s' '{}' > \"$0\"",
            root.configPath, root.lastBackupPath
        ]);
        return true;
    }
}
