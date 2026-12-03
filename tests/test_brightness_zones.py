"""Brightness steps must act on the requested screen.

`Hyprland.focusedMonitor.name` crashes on non-Hyprland compositors and picks
the wrong zone when the focused screen is not the first one. Mouse-wheel zones
pass their own screen; keyboard/IPC callers fall back to the focused screen.
The IPC functions must also be ordinary function bodies: `onPressed:` inside a
function is a JS label, not a signal handler.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BRIGHTNESS = ROOT / "services/Brightness.qml"
CORNERS = ROOT / "modules/ii/screenCorners/ScreenCorners.qml"


class BrightnessZonesTest(unittest.TestCase):
    def setUp(self):
        self.text = BRIGHTNESS.read_text()
        self.corners = CORNERS.read_text()

    def test_no_direct_hyprland_focus_lookup(self):
        self.assertNotIn("Hyprland.focusedMonitor", self.text)

    def test_steps_use_the_requested_screen_or_the_focused_one(self):
        self.assertIn("getMonitorForScreen(screen ?? WM.focusedScreen)", self.text)
        self.assertGreaterEqual(self.text.count("getMonitorForScreen(screen ?? WM.focusedScreen)"), 2)

    def test_corner_wheel_passes_its_own_screen(self):
        self.assertIn("Brightness.increaseBrightness(cornerPanelWindow.screen)", self.corners)
        self.assertIn("Brightness.decreaseBrightness(cornerPanelWindow.screen)", self.corners)

    def test_ipc_functions_call_through_directly(self):
        # `onPressed:` is valid on CompositorGlobalShortcut, so scope the check
        # to the IpcHandler block where it was a JS label inside a function.
        start = self.text.index('target: "brightness"')
        end = self.text.index("CompositorGlobalShortcut", start)
        block = self.text[start:end]
        self.assertRegex(block, r"function increment\(\)\s*\{\s*root\.increaseBrightness\(\)\s*\}")
        self.assertRegex(block, r"function decrement\(\)\s*\{\s*root\.decreaseBrightness\(\)\s*\}")
        self.assertNotIn("onPressed:", block)


if __name__ == "__main__":
    unittest.main()
