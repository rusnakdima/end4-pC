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

    def test_software_brightness_uses_gamma_then_dim_without_stacking(self):
        self.assertIn("Hyprsunset.gammaLowerLimit", SLIDER)
        self.assertIn("Hyprsunset.setGamma(100)", SLIDER)
        self.assertIn("value >= 0.5", SLIDER)

    def test_slider_value_is_a_plain_0_to_1_brightness(self):
        self.assertIn("value: root.displayBrightness", SLIDER)


if __name__ == "__main__":
    unittest.main()
