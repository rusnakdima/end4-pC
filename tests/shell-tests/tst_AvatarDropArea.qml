import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.modules.common.widgets

/**
 * A drop on an avatar surface installs the image into the configured folder
 * and reports the installed path so it can be selected. The helper behind
 * this component is the same one the shell test exercises.
 */
TestCase {
    id: testCase
    name: "AvatarDropArea"
    when: true

    readonly property string tempDir: "/tmp/end4pc-shell-tests/tst_avatar_drop"
    readonly property string sourcePath: tempDir + "/source/photo.png"
    readonly property string folder: tempDir + "/avatars"

    property string installedPath: ""
    property string failedReason: ""

    Process {
        id: seedProc
        command: ["bash", "-c",
            "rm -rf '" + testCase.tempDir + "' && mkdir -p '" + testCase.tempDir + "/source' && " +
            "printf %s 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Zx2kAAAAASUVORK5CYII=' | base64 -d > '" + testCase.sourcePath + "' && " +
            "printf 'not an image' > '" + testCase.tempDir + "/source/note.txt'"]
    }

    Component {
        id: dropComponent
        AvatarDropArea { folder: testCase.folder }
    }

    function init() {
        testCase.installedPath = "";
        testCase.failedReason = "";
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);
    }

    function makeArea() {
        const area = dropComponent.createObject(testCase);
        area.avatarInstalled.connect(path => { testCase.installedPath = path; });
        area.installFailed.connect(reason => { testCase.failedReason = reason; });
        return area;
    }

    function test_drop_installs_image_and_reports_its_path() {
        const area = makeArea();
        area.installFromUrl("file://" + testCase.sourcePath);
        tryCompare(testCase, "installedPath", testCase.folder + "/photo.png", 5000);
        compare(testCase.failedReason, "");
        area.destroy();
    }

    function test_drop_of_unsupported_file_reports_failure() {
        const area = makeArea();
        area.installFromUrl("file://" + testCase.tempDir + "/source/note.txt");
        tryVerify(() => testCase.failedReason !== "", 5000);
        verify(testCase.failedReason.indexOf("unsupported") !== -1, "failure reason: " + testCase.failedReason);
        compare(testCase.installedPath, "");
        area.destroy();
    }

    function test_file_picker_installs_the_selected_image() {
        const area = makeArea();
        // Only the external dialog is replaced; the install path is real.
        area.pickerCommand = ["bash", "-c", "printf '%s' '" + testCase.sourcePath + "'"];
        area.pickFile();
        tryCompare(testCase, "installedPath", testCase.folder + "/photo.png", 5000);
        compare(testCase.failedReason, "");
        area.destroy();
    }
}
