import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common.functions

TestCase {
    id: testCase
    name: "ConfigBackups"
    when: true

    // /tmp/opencode is root-owned in this environment; use the user runtime dir.
    readonly property string runtimeDir: {
        const dir = Quickshell.env("XDG_RUNTIME_DIR") || "";
        return dir.indexOf("/run/user/") === 0
            ? dir : "/run/user/" + (Quickshell.env("UID") || "1000");
    }
    readonly property string tempDir: FileUtils.trimFileProtocol(
        Qt.resolvedUrl("file://" + runtimeDir + "/end4pc-tests/config-backups"))
    readonly property string configFile: tempDir + "/config.json"

    property var reader: null
    property bool readerLoaded: false
    property string readerText: ""

    SignalSpy {
        id: createdSpy
        target: ConfigBackups
        signalName: "backupCreated"
    }
    SignalSpy {
        id: restoredSpy
        target: ConfigBackups
        signalName: "backupRestored"
    }
    SignalSpy {
        id: resetSpy
        target: ConfigBackups
        signalName: "resetDone"
    }
    SignalSpy {
        id: failedSpy
        target: ConfigBackups
        signalName: "backupFailed"
    }

    function readFile(path) {
        if (testCase.reader !== null) {
            testCase.reader.destroy();
            testCase.reader = null;
        }
        testCase.readerLoaded = false;
        testCase.readerText = "";
        testCase.reader = readerComponent.createObject(testCase, { "path": path });
        tryCompare(testCase, "readerLoaded", true, 5000, "could not read " + path);
        return testCase.readerText;
    }

    Component {
        id: readerComponent
        FileView {
            preload: true
            onLoaded: {
                testCase.readerText = text();
                testCase.readerLoaded = true;
            }
        }
    }

    function initTestCase() {
        // A flat user diff tree, not the obsolete {"options":{}} shape.
        seedProc.command = ["bash", "-c",
            "rm -rf \"$1\" && mkdir -p \"$1\" && printf '%s' '{\"search\":{\"prefix\":{\"clipboard\":\";\"}}}' > \"$2\"",
            "seed", testCase.tempDir, testCase.configFile];
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);
        ConfigBackups.configPath = testCase.configFile;
        ConfigBackups.backupDir = testCase.tempDir + "/settings-backups";
        [createdSpy, restoredSpy, resetSpy, failedSpy].forEach(spy => spy.clear());
    }

    function cleanupTestCase() {
        seedProc.command = ["rm", "-rf", testCase.tempDir];
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);
    }

    function test_export_and_list_backup() {
        const before = createdSpy.count;
        const created = ConfigBackups.exportBackup("before-test");
        verify(created, "exportBackup() must report success");
        tryVerify(() => createdSpy.count > before, 3000, "backupCreated never fired");
        tryVerify(() => ConfigBackups.listBackups().some(p => p.includes("before-test")),
                  3000, "listBackups() must include the exported backup");
    }

    function test_import_restores_config() {
        const source = ConfigBackups.listBackups().find(p => p.includes("before-test"));
        verify(source !== undefined, "backup from previous test must exist");
        const restoredBefore = restoredSpy.count;
        verify(!ConfigBackups.importBackup(source, false),
               "import without confirmation must refuse");
        compare(restoredSpy.count, restoredBefore,
                "unconfirmed import must not emit backupRestored");
        verify(ConfigBackups.importBackup(source, true),
               "importBackup() must report success");
        tryVerify(() => restoredSpy.count > restoredBefore, 3000,
                  "backupRestored must be emitted after the copy completes");
        const text = readFile(testCase.configFile);
        compare(JSON.parse(text).search.prefix.clipboard, ";",
                "the imported flat diff must be restored");
    }

    function test_reset_requires_explicit_confirmation() {
        verify(!ConfigBackups.resetToDefaults(false),
               "resetToDefaults(false) must refuse");
        const resetBefore = resetSpy.count;
        const failedBefore = failedSpy.count;
        verify(ConfigBackups.resetToDefaults(true),
               "resetToDefaults(true) must proceed");
        tryVerify(() => resetSpy.count > resetBefore, 3000,
                  "resetDone must be emitted after the write completes");
        compare(failedSpy.count, failedBefore,
                "backupFailed must not be emitted on a successful reset");

        const text = readFile(testCase.configFile);
        compare(JSON.parse(text), {}, "reset must write a flat {} diff");

        const backup = ConfigBackups.listBackups().find(p => p.includes("before-reset"));
        verify(backup !== undefined, "reset must create a backup first");
        verify(readFile(backup).includes('";"'),
               "the pre-reset backup must still contain the old override");
    }

    Process {
        id: seedProc
        onExited: {}
    }
}
