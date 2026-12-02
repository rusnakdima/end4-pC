#!/usr/bin/env python3
"""Clipboard preview must open for a hovered row, not only the current row."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/overview/SearchWidget.qml").read_text(encoding="utf-8")


class ClipboardPreviewHoverTests(unittest.TestCase):
    def test_hover_requests_preview(self):
        # Selection became ListView.isCurrentItem, so onSelectedChanged alone
        # cannot open the popup for a pointer user.
        self.assertIn(
            "onHoveredChanged: root.setPreviewItem(searchItem, searchItem.hovered)",
            SOURCE,
        )

    def test_preview_still_requires_the_setting(self):
        self.assertIn("Config.options.search.clipboardPreviewPopup", SOURCE)


if __name__ == "__main__":
    unittest.main()
