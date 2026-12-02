#!/usr/bin/env python3
"""Static wiring checks for the inline media preview in SearchItem."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/overview/SearchItem.qml").read_text(encoding="utf-8")


class MediaPreviewWiringTests(unittest.TestCase):
    def test_preview_timer_and_loader(self):
        for needle in ("id: mediaPreviewTimer", "interval: 1000", "id: mediaPreviewLoader",
                       "sourcePath: root.rawValue", "ThumbnailImage"):
            self.assertIn(needle, SOURCE)

    def test_video_kind_supported(self):
        self.assertIn('root.mediaKind === "video"', SOURCE)

    def test_audio_kind_excluded(self):
        self.assertNotIn('root.mediaKind === "audio"', SOURCE)

    def test_timer_stops_when_not_selected(self):
        self.assertIn("onSelectedChanged", SOURCE)

    def test_item_declares_media_kind(self):
        self.assertIn('property string mediaKind: entry?.mediaKind ?? ""', SOURCE)

    def test_delegate_errors_fixed(self):
        self.assertIsNone(re.search(r"(?<!root\.)itemName == Quickshell\.clipboardText", SOURCE))
        self.assertEqual(SOURCE.count("root.itemName == Quickshell.clipboardText"), 2)
        self.assertNotIn("size: parent.height", SOURCE)


if __name__ == "__main__":
    unittest.main()
