#!/usr/bin/env python3
"""A stored empty Hyprland option means 'default', not an empty Lua value."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRESETS = (ROOT / "scripts/presets.sh").read_text()
HYPRLAND_CONFIG = (ROOT / "services/HyprlandConfig.qml").read_text()
HYPRLAND_OPTIONS = (ROOT / "services/HyprlandOptions.qml").read_text()


class HyprOptionsEmptyTest(unittest.TestCase):
    def test_set_normalizes_empty_values_for_every_caller(self):
        # applyAllFromConfig re-applies stored mirrors at startup; it used to
        # bypass the [[EMPTY]] conversion, recreating input:accel_profile = "".
        self.assertIn('String(value) === "" ? "[[EMPTY]]"', HYPRLAND_CONFIG)
        self.assertIn("HyprlandConfig.set(entry.key, entry.value)", HYPRLAND_OPTIONS)

    def test_empty_hypr_option_is_sent_as_the_reset_sentinel(self):
        # The Settings UI stores "" for "Default" (e.g. input:accel_profile).
        # Sending it literally makes hyprconfigurator emit `= ""`, which
        # Hyprland rejects for enum options. The configurator understands
        # [[EMPTY]] as "remove this key from shellOverrides/main.lua".
        self.assertIn('"[[EMPTY]]"', PRESETS)
        self.assertIn("if .value == \"\" then", PRESETS)

    def test_null_values_are_still_skipped(self):
        self.assertIn("select(.key != null and .value != null)", PRESETS)


if __name__ == "__main__":
    unittest.main()
