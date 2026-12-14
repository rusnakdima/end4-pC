import QtQuick
import QtTest
import Quickshell.Io
import qs.modules.common.models

/**
 * The avatar lists are folder-driven. Removing an avatar is a record
 * (hiddenAvatars), never a file operation: the file stays on disk and
 * clearing the record brings the avatar back.
 */
TestCase {
    id: testCase
    name: "AvatarFolderModel"
    when: true

    readonly property string tempDir: "/tmp/end4pc-shell-tests/tst_avatar_folder_model"
    readonly property string folder: tempDir + "/avatars"

    Process {
        id: seedProc
        command: ["bash", "-c",
            "rm -rf '" + testCase.tempDir + "' && mkdir -p '" + testCase.folder + "' && " +
            "printf 'png' > '" + testCase.folder + "/a.png' && " +
            "printf 'png' > '" + testCase.folder + "/b.png' && " +
            "printf 'note' > '" + testCase.folder + "/note.txt'"]
    }

    Component {
        id: modelComponent
        AvatarFolderModel {}
    }

    // The surfaces feed `avatars` to a Repeater/GridView and read modelData
    // in the delegate; keep that contract covered.
    Component {
        id: arrayHostComponent
        Item {
            id: host
            property var entries: []
            property var seen: []
            readonly property int seenCount: seen.length
            Repeater {
                model: host.entries
                delegate: Item {
                    required property var modelData
                    Component.onCompleted: host.seen = host.seen.concat([modelData.fileName])
                }
            }
        }
    }

    function init() {
        seedProc.running = true;
        tryCompare(seedProc, "running", false, 5000);
    }

    function makeModel() {
        return modelComponent.createObject(testCase, { folder: testCase.folder, hiddenAvatars: [] });
    }

    function test_lists_only_image_files() {
        const model = makeModel();
        tryCompare(model, "count", 2, 5000);
        const names = model.avatars.map(avatar => avatar.fileName).sort();
        compare(names.join(","), "a.png,b.png");
        model.destroy();
    }

    function test_removing_records_the_path_without_deleting_the_file() {
        const model = makeModel();
        tryCompare(model, "count", 2, 5000);
        const target = model.avatars.find(avatar => avatar.fileName === "a.png").filePath;

        model.hiddenAvatars = model.withoutAvatar(target);
        tryCompare(model, "count", 1, 5000);
        compare(model.avatars[0].fileName, "b.png");

        // The record is the source of truth: clearing it lists the file again,
        // which can only happen if the image was never deleted.
        model.hiddenAvatars = [];
        tryCompare(model, "count", 2, 5000);
        verify(model.avatars.some(avatar => avatar.fileName === "a.png"));
        model.destroy();
    }

    function test_removing_the_same_avatar_twice_keeps_one_record() {
        const model = makeModel();
        tryCompare(model, "count", 2, 5000);
        const target = model.avatars[0].filePath;

        model.hiddenAvatars = model.withoutAvatar(target);
        model.hiddenAvatars = model.withoutAvatar(target);
        compare(model.hiddenAvatars.length, 1);
        model.destroy();
    }

    function test_array_model_delegates_receive_the_entries() {
        const model = makeModel();
        tryCompare(model, "count", 2, 5000);
        const host = arrayHostComponent.createObject(testCase, { entries: model.avatars });
        tryCompare(host, "seenCount", 2, 5000);
        compare(host.seen.sort().join(","), "a.png,b.png");
        host.destroy();
        model.destroy();
    }
}
