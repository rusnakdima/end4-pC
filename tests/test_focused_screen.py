"""The active screen must be resolved once, through the WM abstraction.

Hyprland-only lookups leave `focusedScreen` undefined on Niri, so the OSD
lands on the wrong monitor and brightness is applied to the wrong zone.
Wheel zones can request a specific monitor through GlobalStates.osdScreen,
which uses the same WM fallback.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

WM = ROOT / "services/WM.qml"
GLOBAL_STATES = (ROOT / "GlobalStates.qml").read_text()
OSD_FILES = (
    ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml",
    ROOT / "modules/waffle/onScreenDisplay/WaffleOSD.qml",
    ROOT / "modules/waffle/onScreenDisplay/BrightnessOSD.qml",
)
INDICATOR = ROOT / "modules/ii/onScreenDisplay/indicators/BrightnessIndicator.qml"


class FocusedScreenTest(unittest.TestCase):
    def test_wm_exposes_focused_screen_from_focused_monitor(self):
        text = WM.read_text()
        self.assertIn("property var focusedScreen", text)
        self.assertIn("focusedMonitor?.name", text)
        self.assertIn("Quickshell.screens.find", text)

    def test_osd_uses_shared_focused_screen(self):
        for path in OSD_FILES:
            with self.subTest(path=path):
                text = path.read_text()
                self.assertTrue(
                    "WM.focusedScreen" in text or "GlobalStates.osdScreen" in text,
                    f"{path}: OSD must use the shared screen abstraction",
                )
                self.assertNotIn("Hyprland.focusedMonitor?.name", text)

    def test_global_states_osd_screen_falls_back_to_focus(self):
        self.assertIn("readonly property var osdScreen", GLOBAL_STATES)
        self.assertIn("return WM.focusedScreen", GLOBAL_STATES)

    def test_brightness_indicator_uses_shared_focused_screen(self):
        text = INDICATOR.read_text()
        self.assertIn("GlobalStates.osdScreen", text)
        self.assertNotIn("Hyprland.focusedMonitor?.name", text)


if __name__ == "__main__":
    unittest.main()
