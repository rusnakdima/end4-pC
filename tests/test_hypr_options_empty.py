#!/usr/bin/env python3
"""A stored empty Hyprland option means 'default', not an empty Lua value."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRESETS = (ROOT / "scripts/presets.sh").read_text()


class HyprOptionsEmptyTest(unittest.TestCase):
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
