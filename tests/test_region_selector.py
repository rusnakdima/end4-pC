import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SELECTOR = ROOT / "modules/ii/regionSelector/RegionSelector.qml"
SELECTION = ROOT / "modules/ii/regionSelector/RegionSelection.qml"


class RegionSelectorMultiMonitorTest(unittest.TestCase):
    def test_selector_uses_one_latched_overlay(self):
        text = SELECTOR.read_text()
        self.assertIn("function focusedScreen()", text)
        self.assertIn("Hyprland.focusedMonitor?.name", text)
        self.assertIn("property var targetScreen: null", text)
        self.assertIn("root.targetScreen = root.focusedScreen()", text)
        self.assertIn("screen: root.targetScreen", text)
        # A binding here made the overlay follow the mouse.
        self.assertNotIn("screen: root.focusedScreen()", text)
        self.assertIn("sourceComponent: RegionSelection", text)
        # A per-screen Variants model is what covered every monitor.
        self.assertNotIn("model: Quickshell.screens", text)

    def test_selection_no_longer_needs_per_screen_gating(self):
        text = SELECTION.read_text()
        self.assertNotIn("activeScreenName", text)
        self.assertNotIn("onActiveScreen", text)


if __name__ == "__main__":
    unittest.main()
