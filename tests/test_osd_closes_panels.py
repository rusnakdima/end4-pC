import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GLOBAL_STATES = ROOT / "GlobalStates.qml"
II_OSD = ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml"
WAFFLE_OSD = ROOT / "modules/waffle/onScreenDisplay/WaffleOSD.qml"


def function_body(text, name):
    """Return the braced body of `function <name>(...) { ... }`."""
    marker = "function " + name + "("
    start = text.index(marker)
    brace = text.index("{", start)
    depth = 0
    for i in range(brace, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[brace:i + 1]
    raise AssertionError("unbalanced braces for " + name)


SIDEBAR_FLAGS = ["sidebarLeftOpen", "sidebarRightOpen", "waffleSidebarLeftOpen", "waffleSidebarRightOpen"]

PANEL_FLAGS = [
    "advancedPasteOpen", "imagePreviewOpen", "peekOpen", "barStyleEditorOpen",
    "crosshairOpen", "equalizerOpen", "mediaControlsOpen",
    "settingsOpen", "oskOpen", "overlayOpen", "overviewOpen",
    "windowSwitcherOpen", "regionSelectorOpen", "searchOpen",
    "screenTranslatorOpen", "sessionOpen", "wallpaperSelectorOpen",
]

KEEP_FLAGS = ["osdVolumeOpen", "osdBrightnessOpen", "barOpen", "barHidden", "keybindCaptureArmed"] + SIDEBAR_FLAGS


class OsdClosesPanelsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.global_states = GLOBAL_STATES.read_text()
        cls.ii = II_OSD.read_text()
        cls.waffle = WAFFLE_OSD.read_text()

    def test_globalstates_closes_all_panel_flags(self):
        body = function_body(self.global_states, "closePanels")
        for flag in PANEL_FLAGS:
            with self.subTest(flag=flag):
                self.assertIn(flag + " = false", body)

    def test_close_panels_keeps_osd_bar_and_sidebars(self):
        body = function_body(self.global_states, "closePanels")
        for flag in KEEP_FLAGS:
            with self.subTest(flag=flag):
                self.assertNotIn(flag + " = false", body)

    def test_ii_trigger_dismisses_panels(self):
        self.assertIn(
            "GlobalStates.closePanels()",
            function_body(self.ii, "triggerOsd"),
        )

    def test_waffle_triggers_dismiss_panels(self):
        for name in ("triggerBrightnessOsd", "triggerVolumeOSD"):
            with self.subTest(name=name):
                self.assertIn(
                    "GlobalStates.closePanels()",
                    function_body(self.waffle, name),
                )


if __name__ == "__main__":
    unittest.main()
