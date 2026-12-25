#!/usr/bin/env python3
"""Brightness slider must use the monitor's real backend, never a fixed name."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SLIDER = (ROOT / "modules/ii/sidebarRight/QuickSliders.qml").read_text()


class SoftwareBrightnessSliderTest(unittest.TestCase):
    def test_no_hard_coded_monitor_names(self):
        for name in ("ARZOPA", "eDP-1", "DP-2", "HDMI-"):
            with self.subTest(name=name):
                self.assertNotIn(name, SLIDER)

    def test_backend_is_chosen_from_the_monitor_itself(self):
        self.assertIn("brightnessMonitor?.isSoftware", SLIDER)
        self.assertIn("setNativeBrightness", SLIDER)
        self.assertIn("setSoftwareBrightness", SLIDER)

    def test_helpers_are_declared_on_the_root_item(self):
        # The Loader reads these as `root.displayBrightness` and calls
        # `root.setSoftwareBrightness` / `root.setNativeBrightness`. Declaring
        # them on the child Column compiles but leaves the root without the
        # property: the live shell logged "Unable to assign [undefined] to
        # double" and "Property 'setSoftwareBrightness' ... is not a function",
        # so dragging the brightness slider did nothing.
        for declaration in (
            "property real displayBrightness",
            "function setNativeBrightness",
            "function setSoftwareBrightness",
        ):
            with self.subTest(declaration=declaration):
                lines = [line for line in SLIDER.splitlines() if declaration in line]
                self.assertTrue(lines, "missing " + declaration)
                for line in lines:
                    indent = len(line) - len(line.lstrip())
                    self.assertEqual(indent, 4,
                        declaration + " must be at root scope (4 spaces), got "
                        + repr(line))

    def test_software_brightness_is_linear_and_leaves_gamma_alone(self):
        # The slider reads and writes the monitor's own brightness level for
        # both native and software backends. The old half-range gamma mapping
        # drove the dim layer to 99% opaque below the split (a black screen)
        # and made the OSD disagree with the slider; gamma stays independent.
        self.assertIn("monitor.brightness ?? 1", SLIDER)
        self.assertIn("root.brightnessMonitor?.setBrightness(value)", SLIDER)
        self.assertNotIn("Hyprsunset.setGamma", SLIDER)
        self.assertNotIn("gammaLowerLimit", SLIDER)

    def test_slider_value_is_a_plain_0_to_1_brightness(self):
        self.assertIn("value: root.displayBrightness", SLIDER)


if __name__ == "__main__":
    unittest.main()
