"""An OSD spawned for a key press must appear on the right screen.

Assigning `screen` only from `onFocusedScreenChanged` leaves a newly created
window on the default monitor: the change already happened before the
window existed, so the handler never runs for the spawn that matters.

Wheel zones can target a specific monitor, so the OSD binds the shared
`GlobalStates.osdScreen` (which falls back to the focused screen) rather than
reading focus directly.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OSD_FILES = (
    ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml",
    ROOT / "modules/waffle/onScreenDisplay/WaffleOSD.qml",
)
GLOBAL_STATES = (ROOT / "GlobalStates.qml").read_text()


class OsdScreenBindingTest(unittest.TestCase):
    def test_panel_window_binds_screen_at_creation(self):
        for path in OSD_FILES:
            with self.subTest(path=path):
                text = path.read_text()
                self.assertIn("screen: ", text)
                self.assertTrue(
                    "screen: GlobalStates.osdScreen" in text
                    or "screen: WM.focusedScreen" in text
                    or "screen: root.focusedScreen" in text,
                    f"{path}: PanelWindow must bind screen to the shared OSD screen",
                )

    def test_shared_osd_screen_falls_back_to_focus(self):
        self.assertIn("readonly property var osdScreen", GLOBAL_STATES)
        self.assertIn("return WM.focusedScreen", GLOBAL_STATES)

    def test_no_change_only_screen_assignment_remains(self):
        for path in OSD_FILES:
            with self.subTest(path=path):
                text = path.read_text()
                self.assertNotIn("onFocusedScreenChanged", text)
                self.assertNotIn(".screen = ", text)


if __name__ == "__main__":
    unittest.main()
