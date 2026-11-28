"""The active screen must be resolved once, through the WM abstraction.

Hyprland-only lookups leave `focusedScreen` undefined on Niri, so the OSD
lands on the wrong monitor and brightness is applied to the wrong zone.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

WM = ROOT / "services/WM.qml"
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
                self.assertIn("WM.focusedScreen", text)
                self.assertNotIn("Hyprland.focusedMonitor?.name", text)

    def test_brightness_indicator_uses_shared_focused_screen(self):
        text = INDICATOR.read_text()
        self.assertIn("WM.focusedScreen", text)
        self.assertNotIn("Hyprland.focusedMonitor?.name", text)


if __name__ == "__main__":
    unittest.main()
