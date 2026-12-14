import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SELECTOR = ROOT / "modules/ii/regionSelector/RegionSelector.qml"
SELECTION = ROOT / "modules/ii/regionSelector/RegionSelection.qml"
ACTION = ROOT / "modules/common/utils/ScreenshotAction.qml"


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


class OcrLanguageHandlingTest(unittest.TestCase):
    """Snip OCR must feed tesseract real recognition languages only."""

    def setUp(self):
        self.text = ACTION.read_text()

    def test_orientation_and_equation_models_are_not_languages(self):
        # osd is the orientation/script detector and equ the equation model;
        # --list-langs lists them but -l osd alone turns English into garbage.
        self.assertIn("grep -vxE 'osd|equ'", self.text)
        self.assertNotIn("tesseract --list-langs | awk 'NR>1{print $1}'", self.text)

    def test_configured_languages_are_intersected_with_installed(self):
        self.assertIn("advancedPaste?.ocrLanguages", self.text)
        self.assertIn('grep -qx "$lang"', self.text)

    def test_missing_language_data_is_reported_not_silently_dropped(self):
        self.assertIn("OCR unavailable", self.text)


if __name__ == "__main__":
    unittest.main()
