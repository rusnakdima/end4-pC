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

    def test_detection_is_verified_not_syntax_only(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("clipboard-classify", text)
        self.assertIn("root.clipboardClassification[text]", text)
        self.assertNotIn("commandLike", text)
        self.assertNotIn("pathLike", text)

    def test_context_action_uses_default_apps(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn('defaultAppCommand("terminal", "apps")', text)
        self.assertIn('defaultAppCommand("filemanager", "apps-4")', text)
        self.assertIn("DefaultApps.commandFor(bindId)", text)

    def test_context_action_injected(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("const ctxDesc = root.clipboardContextAction(entry);", text)


if __name__ == "__main__":
    unittest.main()
