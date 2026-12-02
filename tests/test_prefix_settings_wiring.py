#!/usr/bin/env python3
"""Prefix fields in Settings must apply reliably and have one source each."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/settings/pages/SpotlightConfig.qml").read_text(encoding="utf-8")

PREFIX_KEYS = (
    "action", "app", "clipboard", "emojis", "symbols",
    "math", "shellCommand", "webSearch", "keybinds",
)


class PrefixSettingsTests(unittest.TestCase):
    def test_each_prefix_has_exactly_one_settings_writer(self):
        for key in PREFIX_KEYS:
            with self.subTest(prefix=key):
                writes = re.findall(rf"Config\.options\.search\.prefix\.{key}\s*=", SOURCE)
                self.assertEqual(len(writes), 1)

    def test_prefix_fields_are_debounced(self):
        # Immediate writes on every keystroke race with Config's 50 ms file
        # reload, which drops characters while the user types a prefix.
        for key in PREFIX_KEYS:
            with self.subTest(prefix=key):
                block = re.search(
                    rf"value:\s*Config\.options\.search\.prefix\.{key}\s*\n\s*onValueChanged:\s*\{{(?P<body>.*?)\n\s*\}}",
                    SOURCE,
                    re.S,
                )
                self.assertIsNotNone(block, f"no prefix field for {key}")
                self.assertIn("SaveTimer.restart()", block.group("body"))
                self.assertNotIn(f"Config.options.search.prefix.{key} = value", block.group("body"))

    def test_clipboard_prefix_switch_never_writes_empty_string(self):
        self.assertNotIn('prefix.clipboard = checked ? ";" : ""', SOURCE)


if __name__ == "__main__":
    unittest.main()
