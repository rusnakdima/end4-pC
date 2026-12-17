import QtQuick
import QtTest
import qs.modules.common.utils

/**
 * Tests for the screenshot annotation editor: the backend precedence and the
 * pure helpers of the ScreenshotEditor service.
 */
TestCase {
    name: "ScreenshotEditor"

    function test_backend_precedence() {
        compare(ScreenshotAction.effectiveBackend("native", false), "native");
        compare(ScreenshotAction.effectiveBackend("native", true), "satty");
        compare(ScreenshotAction.effectiveBackend("satty", false), "satty");
        compare(ScreenshotAction.effectiveBackend("swappy", true), "swappy");
        compare(ScreenshotAction.effectiveBackend(undefined, false), "native");
    }
}
