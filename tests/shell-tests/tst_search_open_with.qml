import QtQuick
import QtTest
import qs.services
import qs.modules.common

TestCase {
    id: testCase
    name: "SearchOpenWith"
    when: true

    function saveSettings() {
        return {
            folders: Config.options.search.openWith.folders,
            files: Config.options.search.openWith.files,
            images: Config.options.search.openWith.images,
            video: Config.options.search.openWith.video,
            audio: Config.options.search.openWith.audio
        };
    }

    function restoreSettings(saved) {
        Config.options.search.openWith.folders = saved.folders;
        Config.options.search.openWith.files = saved.files;
        Config.options.search.openWith.images = saved.images;
        Config.options.search.openWith.video = saved.video;
        Config.options.search.openWith.audio = saved.audio;
    }

    function test_configured_media_command_is_used() {
        const saved = saveSettings();
        Config.options.search.openWith.images = "eog";
        const command = LauncherSearch.openWithCommand("image");
        const args = LauncherSearch.buildOpenArgs("/tmp/my picture.png", "image");
        restoreSettings(saved);
        compare(command, "eog");
        compare(args, ["bash", "-c", "eog '/tmp/my picture.png'"]);
    }

    function test_empty_command_falls_back_to_xdg_open() {
        const saved = saveSettings();
        Config.options.search.openWith.video = "";
        const args = LauncherSearch.buildOpenArgs("/tmp/clip.mkv", "video");
        restoreSettings(saved);
        compare(args, ["xdg-open", "/tmp/clip.mkv"]);
    }

    function test_folder_kind_maps_to_folders_command() {
        const saved = saveSettings();
        Config.options.search.openWith.folders = "dolphin";
        const command = LauncherSearch.openWithCommand("folder");
        const args = LauncherSearch.buildOpenArgs("/tmp/Documents", "folders");
        restoreSettings(saved);
        compare(command, "dolphin");
        compare(args, ["bash", "-c", "dolphin '/tmp/Documents'"]);
    }
}
