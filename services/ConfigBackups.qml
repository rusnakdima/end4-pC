pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

Singleton {
    id: root

    property string configPath: Config.filePath ?? `${FileUtils.trimFileProtocol(Directories.config)}/config.json`
    property string backupDir: `${FileUtils.trimFileProtocol(Directories.config)}/settings-backups`

    signal backupsChanged()
    signal backupCreated(string path)
    signal backupFailed(string path)
    signal backupRestored(string path)
    signal resetDone()

    property string lastBackupPath: ""
    property var pendingBackupCallback: null

    FolderListModel {
        id: backupsModel
        folder: Qt.resolvedUrl(root.backupDir)
        showDirs: false
        nameFilters: ["*.json"]
        onCountChanged: root.backupsChanged()
    }

    Component.onCompleted: root.ensureBackupDir()

    function ensureBackupDir() {
        Quickshell.execDetached(["mkdir", "-p", root.backupDir]);
    }

    function listBackups() {
        const paths = [];
        for (let i = 0; i < backupsModel.count; i++) {
            paths.push(FileUtils.trimFileProtocol(backupsModel.get(i, "filePath")));
        }
        return paths.sort().reverse();
    }

    function exportBackup(label) {
        root.ensureBackupDir();
        const safeLabel = String(label ?? "manual").replace(/[^a-zA-Z0-9_-]/g, "-");
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        const path = `${root.backupDir}/${stamp}-${safeLabel}.json`;
        Quickshell.execDetached(["cp", root.configPath, path]);
        root.backupCreated(path);
        return true;
    }

    /* Backup first, then run `callback` only after cp has actually finished.
     * Config writes are debounced, so a detached cp could otherwise snapshot
     * the post-reset file and leave the user with no way back. */
    function exportBackupThen(label, callback) {
        root.ensureBackupDir();
        const safeLabel = String(label ?? "manual").replace(/[^a-zA-Z0-9_-]/g, "-");
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        root.lastBackupPath = `${root.backupDir}/${stamp}-${safeLabel}.json`;
        root.pendingBackupCallback = callback ?? null;
        backupProcess.exec(["cp", root.configPath, root.lastBackupPath]);
        return true;
    }

    Process {
        id: backupProcess
        onExited: (exitCode) => {
            const done = root.lastBackupPath;
            const callback = root.pendingBackupCallback;
            root.pendingBackupCallback = null;
            if (exitCode !== 0) {
                root.backupFailed(done);
                return;
            }
            root.backupCreated(done);
            if (callback) callback();
        }
    }

    function importBackup(path, confirm) {
        if (confirm !== true || !path || path.length === 0) return false;
        root.ensureBackupDir();
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        const backup = `${root.backupDir}/${stamp}-before-import.json`;
        Quickshell.execDetached(["bash", "-c", `mkdir -p "$1" && cp "$0" "$1" && cp "$2" "$0"`, root.configPath, backup, path]);
        root.backupCreated(backup);
        root.backupRestored(path);
        return true;
    }

    function resetToDefaults(confirm) {
        if (confirm !== true) return false;
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        const backup = `${root.backupDir}/${stamp}-before-reset.json`;
        Quickshell.execDetached(["bash", "-c", `mkdir -p "$1" && cp "$0" "$1" && printf '%s' '{"options":{}}' > "$0"`, root.configPath, backup]);
        root.backupCreated(backup);
        root.resetDone();
        return true;
    }
}
