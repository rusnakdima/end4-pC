import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services

TestCase {
    id: testCase
    name: "ConfigBackups"
    when: true

    readonly property string tempDir: "/tmp/opencode/config-backups-test"
    readonly property string configFile: tempDir + "/config.json"

    function initTestCase() {
        Quickshell.execDetached(["mkdir", "-p", tempDir]);
        wait(500);
        Quickshell.execDetached(["bash", "-c", "printf '%s' '{\"options\":{\"test\":{\"value\":1}}}' > " + configFile]);
        wait(700);
        ConfigBackups.configPath = configFile;
        ConfigBackups.backupDir = tempDir + "/settings-backups";
    }

    function cleanupTestCase() {
        Quickshell.execDetached(["rm", "-rf", tempDir]);
        wait(300);
    }

    function test_export_and_list_backup() {
        const created = ConfigBackups.exportBackup("before-test");
        verify(created, "exportBackup() must report success");
        wait(800);
        const backups = ConfigBackups.listBackups();
        verify(backups.some(path => path.includes("before-test")), "listBackups() must include the exported backup");
    }

    function test_import_restores_config() {
        const source = ConfigBackups.listBackups().find(path => path.includes("before-test"));
        verify(source !== undefined, "backup from previous test must exist");
        verify(!ConfigBackups.importBackup(source, false), "import without confirmation must refuse");
        const restored = ConfigBackups.importBackup(source, true);
        verify(restored, "importBackup() must report success");
        wait(800);
    }

    function test_reset_requires_explicit_confirmation() {
        const denied = ConfigBackups.resetToDefaults(false);
        verify(!denied, "resetToDefaults(false) must refuse");
        const done = ConfigBackups.resetToDefaults(true);
        verify(done, "resetToDefaults(true) must proceed");
        wait(800);
        const backup = ConfigBackups.listBackups().find(path => path.includes("before-reset"));
        verify(backup !== undefined, "reset must create a backup first");
        backupView.path = backup;
        tryVerify(() => backupView.text().includes('"test"'), 2000);
    }

    FileView {
        id: backupView
    }
}
