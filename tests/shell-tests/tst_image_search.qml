import QtQuick
import QtTest
import Quickshell
import qs.modules.common
import qs.modules.common.utils

/**
 * The Google Lens snip action must upload the crop before opening the
 * search, encode the resulting URL, report a failed upload instead of
 * opening an empty search, and always remove the temporary crop.
 */
TestCase {
    id: testCase
    name: "ImageSearch"
    when: true

    function searchScript() {
        const command = ScreenshotAction.getCommand(
            10, 20, 30, 40, "/tmp/shot.png",
            ScreenshotAction.Action.Search, "", false, false, "");
        return command[2];
    }

    function test_search_uploads_before_opening() {
        const script = searchScript();
        verify(script.includes(Directories.scriptPath + "/images/upload_for_search.py"),
               "the search must go through the upload helper: " + script);
        verify(script.indexOf("upload_for_search.py") < script.indexOf("xdg-open"),
               "the upload must run before the browser opens");
    }

    function test_search_encodes_the_uploaded_url() {
        verify(searchScript().includes("@uri"), "the image URL must be percent-encoded");
    }

    function test_failed_upload_is_reported_not_opened() {
        const script = searchScript();
        verify(script.includes("Image search failed"));
        verify(script.includes("notify-send"));
        verify(script.includes("reason=$(sed -n 's/^upload-for-search: //p'"),
               "the failure must name the host errors");
    }

    function test_large_crops_are_shrunk_before_upload() {
        verify(searchScript().includes("-resize '2560x2560>'"),
               "an oversized crop must be shrunk before it is uploaded");
    }

    function test_search_always_removes_the_crop() {
        verify(searchScript().includes("rm '/tmp/shot.png'"));
    }

    function test_open_command_follows_the_config() {
        const saved = Config.options.search.imageSearch.openCommand;
        Config.options.search.imageSearch.openCommand = "zen-browser --new-tab";
        const script = searchScript();
        Config.options.search.imageSearch.openCommand = saved;
        verify(script.includes("zen-browser --new-tab"), script);
    }
}
