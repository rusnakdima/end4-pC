import shutil
import subprocess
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


class WindowTargetTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which("node"), "requires Node to run QML JavaScript")
    def test_dim_overlay_and_partial_panel_on_both_outputs(self):
        text = SELECTION.read_text()
        windows = text.split("property list<var> windowRegions: ", 1)[1].split(
            "    readonly property", 1)[0]
        layers = text.split("property list<var> layerRegions: ", 1)[1].split(
            "    // Config", 1)[0]
        handler = text[text.index("function updateTargetedRegion"):text.index("property real regionWidth:")]
        subprocess.run(["node", "-e", handler + """
            const assert = require("node:assert/strict");
            const root = {monitor: {name: "out"}, monitorOffsetY: 0,
                activeWorkspaceId: 11, enableContentRegions: false, imageRegions: []};
            for (const x of [0, 1920]) {
                root.monitorOffsetX = x;
                root.windows = [{workspace: {id: 11}, at: [x + 5, 50], size: [1910, 1025]}];
                root.layers = {out: {levels: {"2": [
                    {namespace: "end4:brightness-dim", x, y: 0, w: 1920, h: 1080},
                    {namespace: "panel", x: x + 20, y: 60, w: 100, h: 100}
                ]}}};
                for (const enabled of [false, true]) {
                    root.enableLayerRegions = enabled;
                    root.enableWindowRegions = true;
                    root.layerRegions = (() => """ + layers + """)();
                    root.windowRegions = """ + windows + """;
                    updateTargetedRegion(500, 500);
                    assert.equal(root.targetedRegionX, 5);
                    assert.equal(root.targetedRegionWidth, 1910);
                    updateTargetedRegion(50, 80);
                    assert.equal(root.targetedRegionWidth, enabled ? 100 : 1910);
                    root.enableWindowRegions = false;
                    updateTargetedRegion(500, 500);
                    assert.equal(root.targetedRegionWidth, 0);
                }
            }
        """], check=True)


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
