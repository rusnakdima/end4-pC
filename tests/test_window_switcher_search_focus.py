#!/usr/bin/env python3
"""The pinned deck keeps its shortcuts; Ctrl+K is the only way into search."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/windowSwitcher/WindowSwitcher.qml").read_text(encoding="utf-8")


def lines_after(marker, count):
    index = SOURCE.index(marker)
    return "\n".join(SOURCE[index:].splitlines()[:count])


class WindowSwitcherSearchFocusTests(unittest.TestCase):
    def test_pinning_does_not_focus_the_field(self):
        # onLockedChanged has no nested braces, so the body is plain text.
        match = re.search(r"onLockedChanged:\s*\{(?P<body>[^}]*)\}", SOURCE)
        self.assertIsNotNone(match)
        self.assertIn("stage.forceActiveFocus()", match.group("body"))
        self.assertNotIn("searchField.forceActiveFocus()", match.group("body"))

    def test_focus_retry_returns_to_the_deck(self):
        window = lines_after("id: focusRetry", 10)
        self.assertIn("stage.forceActiveFocus()", window)
        self.assertNotIn("searchField.forceActiveFocus()", window)

    def test_ctrl_k_enters_search(self):
        window = lines_after("root.locked && event.key === Qt.Key_K", 3)
        self.assertIn("searchField.forceActiveFocus()", window)

    def test_ctrl_k_leaves_search(self):
        window = lines_after("id: searchField", 45)
        self.assertIn("event.key === Qt.Key_K", window)
        self.assertIn("stage.forceActiveFocus()", window)

    def test_stage_swallows_tab(self):
        # The stage handler is the first Keys.onPressed in the file.
        window = lines_after("Keys.onPressed: event => {", 80)
        self.assertIn("Qt.Key_Tab", window)

    def test_footer_hint_names_ctrl_k(self):
        self.assertIn('label: "Ctrl K"', SOURCE)


if __name__ == "__main__":
    unittest.main()
