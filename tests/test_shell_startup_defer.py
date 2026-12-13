#!/usr/bin/env python3
"""shell.qml startup contract: only first-frame work runs synchronously.

Hyprsunset (night-light state) and the Bluetooth restore check decide
nothing about the first rendered frame, but loading their singletons in
Component.onCompleted delays the bar and wallpaper. They belong in the
deferred timer batch like the other non-visual services.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHELL = ROOT / "shell.qml"


def block_after(text, marker):
    start = text.index(marker)
    brace = text.index("{", start)
    depth = 0
    for i in range(brace, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[brace:i]
    raise AssertionError("unbalanced braces after %r" % marker)


class ShellStartupDeferTests(unittest.TestCase):
    def setUp(self):
        self.text = SHELL.read_text()

    def test_non_visual_services_not_loaded_synchronously(self):
        completed = block_after(self.text, "Component.onCompleted:")
        self.assertNotIn("Hyprsunset.load()", completed)
        self.assertNotIn("BluetoothRestore.ensureLoaded()", completed)
        # First-frame work stays synchronous.
        self.assertIn("MaterialThemeLoader.reapplyTheme()", completed)

    def test_non_visual_services_loaded_in_deferred_batch(self):
        deferred = block_after(self.text, "id: deferredInitTimer")
        self.assertIn("Hyprsunset.load()", deferred)
        self.assertIn("BluetoothRestore.ensureLoaded()", deferred)


if __name__ == "__main__":
    unittest.main()
