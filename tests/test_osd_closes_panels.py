import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GLOBAL_STATES = ROOT / "GlobalStates.qml"
II_OSD = ROOT / "modules/ii/onScreenDisplay/OnScreenDisplay.qml"
WAFFLE_OSD = ROOT / "modules/waffle/onScreenDisplay/WaffleOSD.qml"
OVERLAY = ROOT / "modules/ii/overlay/Overlay.qml"
STYLED_SLIDER = ROOT / "modules/common/widgets/StyledSlider.qml"
WAFFLE_SLIDER = ROOT / "modules/waffle/looks/WSlider.qml"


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


class PassiveOsdTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.global_states = GLOBAL_STATES.read_text()
        cls.ii = II_OSD.read_text()
        cls.waffle = WAFFLE_OSD.read_text()
        cls.overlay = OVERLAY.read_text()
        cls.styled_slider = STYLED_SLIDER.read_text()
        cls.waffle_slider = WAFFLE_SLIDER.read_text()

    def test_osd_triggers_still_show_the_osd(self):
        cases = (
            (self.ii, "triggerOsd", "GlobalStates.osdVolumeOpen = true"),
            (self.waffle, "triggerBrightnessOsd", "GlobalStates.osdBrightnessOpen = true"),
            (self.waffle, "triggerVolumeOSD", "GlobalStates.osdVolumeOpen = true"),
        )
        for text, name, expected in cases:
            with self.subTest(trigger=name):
                self.assertIn(expected, function_body(text, name))

    def test_osd_triggers_do_not_close_panels_or_change_focus(self):
        """The OSD is purely visual: it must leave panels and focus alone."""
        triggers = (
            (self.ii, "triggerOsd"),
            (self.waffle, "triggerBrightnessOsd"),
            (self.waffle, "triggerVolumeOSD"),
        )
        for text, name in triggers:
            with self.subTest(trigger=name):
                body = function_body(text, name)
                self.assertNotIn("closePanels", body)
                self.assertNotIn("FocusGrab", body)
                self.assertNotIn("keyboardFocus", body)

    def test_no_slider_interaction_state_is_needed(self):
        for text, name in (
            (self.global_states, "GlobalStates"),
            (self.styled_slider, "StyledSlider"),
            (self.waffle_slider, "WSlider"),
            (self.overlay, "Overlay"),
        ):
            with self.subTest(file=name):
                for marker in (
                    "sliderInteractionActive",
                    "reportsOsdInteraction",
                    "flagSliderWheel",
                ):
                    self.assertNotIn(marker, text)

    def test_overlay_is_not_hidden_by_the_osd(self):
        self.assertNotIn("osdActive", self.overlay)
        self.assertIn("active: GlobalStates.overlayOpen || OverlayContext.hasPinnedWidgets", self.overlay)
        self.assertIn("visible: true", self.overlay)


if __name__ == "__main__":
    unittest.main()
