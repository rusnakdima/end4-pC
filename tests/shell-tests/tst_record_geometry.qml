import QtQuick
import QtTest
import Quickshell
import qs.modules.common
import qs.modules.common.utils

/**
 * Regression tests for the region-recording geometry.
 *
 * The crop coordinates that the region selector hands to ImageMagick are
 * monitor-local *physical* pixels (the frozen screenshot is captured at the
 * output's buffer resolution). `wf-recorder --geometry` instead takes the
 * compositor layout coordinates that slurp prints: global based and in
 * logical pixels. Passing the crop numbers straight through made a recording
 * of a zone on a secondary monitor capture the primary monitor's content, and
 * made HiDPI zones record the wrong size.
 */
TestCase {
    id: testCase
    name: "RecordGeometry"
    when: true

    function test_recording_region_on_a_secondary_monitor_is_translated() {
        // Monitor 2 starts at x=1920. A zone at (100,50) on that monitor must
        // move into the global layout; widths stay in logical pixels.
        compare(ScreenshotAction.recordingRegionFor(100, 50, 400, 300, 1920, 0),
                "2020,50 400x300");
    }

    function test_recording_region_on_the_primary_monitor_is_unchanged() {
        compare(ScreenshotAction.recordingRegionFor(10, 20, 30, 40, 0, 0),
                "10,20 30x40");
    }

    function test_recording_region_supports_negative_offsets() {
        // A monitor placed left of / above the primary one has a negative
        // position in Hyprland's layout.
        compare(ScreenshotAction.recordingRegionFor(0, 0, 1920, 1080, -1920, -1080),
                "-1920,-1080 1920x1080");
    }

    function test_record_command_uses_the_global_recording_region() {
        const cmd = ScreenshotAction.getCommand(
            100, 50, 400, 300, "/tmp/shot.png",
            ScreenshotAction.Action.Record, "", false, false,
            "2020,50 400x300");
        compare(cmd[0], "bash");
        verify(cmd[2].includes(Directories.recordScriptPath));
        verify(cmd[2].includes("--region '2020,50 400x300'"));
    }

    function test_record_with_sound_command_uses_the_global_recording_region() {
        const cmd = ScreenshotAction.getCommand(
            0, 0, 10, 10, "/tmp/shot.png",
            ScreenshotAction.Action.RecordWithSound, "", true, false,
            "1920,0 10x10");
        verify(cmd[2].includes("--region '1920,0 10x10'"));
        verify(cmd[2].includes("--sound"));
    }
}
