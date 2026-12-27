#!/usr/bin/env python3
"""Static contract tests for the greeter battery indicator.

SDDM exposes no battery API to QML, so the indicator polls
/sys/class/power_supply through XMLHttpRequest. That read only works
when the greeter environment carries QML_XHR_ALLOW_FILE_READ=1 (Qt
disables local-file XHR by default), and it must degrade to invisible --
never a broken login screen -- on machines without a battery or without
that variable. The glyph mirrors the shell's default "bar" battery
style (fill + percentage inside, bolt while charging, error colour at
the shell's 20% low threshold).
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
THEME = ROOT / "sddm/ii-sddm-theme/Components"
BATTERY = THEME / "BatteryIndicator.qml"
MERGER = ROOT / "scripts/sddm/merge-sddm-conf.py"


class BatteryIndicatorTests(unittest.TestCase):
    def setUp(self):
        self.text = BATTERY.read_text()

    def test_component_exists_in_theme(self):
        self.assertTrue(BATTERY.is_file())

    def test_reads_power_supply_capacity_and_status(self):
        self.assertIn("/sys/class/power_supply/", self.text)
        self.assertIn('"/capacity"', self.text)
        self.assertIn('"/status"', self.text)
        self.assertIn('"Charging"', self.text)

    def test_probes_common_battery_names_not_only_bat0(self):
        for name in ("BAT0", "BAT1", "CMB0"):
            self.assertIn(f'"{name}"', self.text)

    def test_hidden_when_no_battery_found(self):
        self.assertIn("readonly property bool present: _found > 0", self.text)
        self.assertIn("visible: present", self.text)
        self.assertIn("implicitWidth: present ? 33 : 0", self.text)

    def test_shell_bar_glyph_semantics(self):
        # Bolt only while charging below full; error colour at the low
        # threshold; percentage rendered inside the filled pill.
        self.assertIn("percentage < 1", self.text)
        self.assertIn("Colors.error", self.text)
        self.assertIn("lowThreshold: 20", self.text)
        self.assertIn("textOnFillColor", self.text)

    def test_file_read_env_var_is_managed(self):
        merger = MERGER.read_text()
        self.assertIn("QML_XHR_ALLOW_FILE_READ=1", merger)


class BatteryWiringTests(unittest.TestCase):
    def test_ii_login_shows_battery_pill(self):
        text = (THEME / "IILoginInterface.qml").read_text()
        self.assertIn("BatteryIndicator", text)
        self.assertIn("batteryIndicator.present", text)

    def test_waffle_login_shows_battery_at_bottom_right(self):
        text = (THEME / "WaffleLoginInterface.qml").read_text()
        self.assertIn("BatteryIndicator", text)
        # Anchored at the root (above the lock-screen layer) at the
        # spot left of the tray row, so it shows before unlocking too.
        self.assertIn("rightMargin: 267", text)
        self.assertIn("bottomMargin: 36", text)
        self.assertIn("z: 6", text)


if __name__ == "__main__":
    unittest.main()
