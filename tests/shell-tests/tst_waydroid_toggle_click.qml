import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.ii.sidebarRight.quickToggles.androidStyle

/**
 * Real mouse clicks on the Waydroid quick toggle must start/stop the
 * session through the service (regression: an expanded tile's body click
 * used to reopen the full UI instead of stopping, and a cold start was
 * killed by the action timeout before `session start` ever ran).
 *
 * This test only runs under tests/test_waydroid_toggle_ui.py, which boots
 * the harness on a separate Xvfb display (:99) with a stubbed `waydroid`
 * binary and helper. In the normal suite it is skipped, so no real
 * Waydroid session is ever touched.
 */
TestCase {
    id: testCase
    name: "WaydroidToggleClick"
    // `when: false` would leave this file unreported and hang the harness
    // watchdog, so gate inside the tests instead (and keep the window
    // hidden) when the stub environment is absent.
    readonly property bool stubEnabled: Quickshell.env("WAYDROID_UI_TEST_STUB") === "1"

    Window {
        id: win
        visible: testCase.stubEnabled
        width: 640
        height: 160
        color: "transparent"

        AndroidWaydroidToggle {
            id: tileSmall
            x: 0
            y: 0
            width: 90
            height: 64
            buttonIndex: 0
            buttonData: ({ "type": "waydroid", "size": 1 })
            expandedSize: false
            baseCellWidth: 80
            baseCellHeight: 56
            cellSpacing: 6
            cellSize: 1
        }

        AndroidWaydroidToggle {
            id: tileExpanded
            x: 100
            y: 0
            width: 220
            height: 64
            buttonIndex: 1
            buttonData: ({ "type": "waydroid", "size": 2 })
            expandedSize: true
            baseCellWidth: 80
            baseCellHeight: 56
            cellSpacing: 6
            cellSize: 2
        }
    }

    function waitSession(want) {
        for (let i = 0; i < 150; ++i) {
            if (Waydroid.session === want) return true;
            Waydroid.refresh();
            wait(100);
        }
        return Waydroid.session === want;
    }

    function ensureRunning() {
        if (Waydroid.session !== "RUNNING")
            Waydroid.start();
        return waitSession("RUNNING");
    }

    function test_expanded_body_click_toggles_instead_of_opening_ui() {
        if (!stubEnabled) { verify(true, "skipped: WAYDROID_UI_TEST_STUB not set"); return; }
        verify(ensureRunning(), "stub session never reached RUNNING");
        wait(300);
        // Click the text/body area of the expanded tile (icon is at left).
        mouseClick(tileExpanded, tileExpanded.width * 0.78, tileExpanded.height / 2, Qt.LeftButton);
        verify(waitSession("STOPPED"),
               "expanded body click did not stop Waydroid (session=" + Waydroid.session + ")");
    }

    function test_tile_click_toggles_stop_start_stop() {
        if (!stubEnabled) { verify(true, "skipped: WAYDROID_UI_TEST_STUB not set"); return; }
        verify(ensureRunning(), "stub session never reached RUNNING");
        wait(300);
        mouseClick(tileSmall, tileSmall.width / 2, tileSmall.height / 2, Qt.LeftButton);
        verify(waitSession("STOPPED"),
               "first tile click did not stop Waydroid (session=" + Waydroid.session + ")");
        wait(300);
        mouseClick(tileSmall, tileSmall.width / 2, tileSmall.height / 2, Qt.LeftButton);
        verify(waitSession("RUNNING"),
               "second tile click did not start Waydroid (session=" + Waydroid.session + ")");
        wait(300);
        mouseClick(tileSmall, tileSmall.width / 2, tileSmall.height / 2, Qt.LeftButton);
        verify(waitSession("STOPPED"),
               "third tile click did not stop Waydroid (session=" + Waydroid.session + ")");
    }
}
