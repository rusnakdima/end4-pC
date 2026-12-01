#!/usr/bin/env python3
"""Static wiring checks for the clipboard contextual action button."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class ClipboardContextButtonTests(unittest.TestCase):
    def test_context_action_function_present(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("function clipboardContextAction(entryRaw)", text)
        self.assertIn("folder_open", text)
        self.assertIn("xdg-open", text)
        self.assertIn("file-open", text)
        self.assertIn("run-shell", text)

    def test_context_action_injected(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("const ctxDesc = root.clipboardContextAction(entry);", text)


if __name__ == "__main__":
    unittest.main()
