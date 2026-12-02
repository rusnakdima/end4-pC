#!/usr/bin/env python3
"""Search rows must not reserve space for an inline media thumbnail."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class MediaPreviewRemovedTests(unittest.TestCase):
    def setUp(self):
        self.item = (REPO / "modules/ii/overview/SearchItem.qml").read_text(encoding="utf-8")
        self.result = (REPO / "modules/common/models/LauncherSearchResult.qml").read_text(encoding="utf-8")
        self.engine = (REPO / "services/LauncherSearch.qml").read_text(encoding="utf-8")

    def test_no_preview_loader_or_timer(self):
        for needle in ("mediaPreviewLoader", "mediaPreviewTimer", "ThumbnailImage"):
            self.assertNotIn(needle, self.item)

    def test_no_media_kind_field(self):
        self.assertNotIn("mediaKind", self.item)
        self.assertNotIn("mediaKind", self.result)
        self.assertNotIn("mediaKind", self.engine)

    def test_delegate_errors_stay_fixed(self):
        self.assertEqual(self.item.count("root.itemName == Quickshell.clipboardText"), 2)
        self.assertNotIn("size: parent.height", self.item)


if __name__ == "__main__":
    unittest.main()
