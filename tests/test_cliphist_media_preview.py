#!/usr/bin/env python3
"""Clipboard video previews: recordings copy their file URI as
text/uri-list, history keeps that URI, and the clipboard UI previews
video/image file entries (poster + play)."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


class CliphistMediaPreviewTests(unittest.TestCase):
    def test_record_script_copies_file_uri_and_stores_history(self):
        text = read("scripts/videos/record.sh")
        self.assertIn("wl-copy --type text/uri-list", text)
        self.assertNotIn("wl-copy --type video/mp4", text)
        self.assertIn("cliphist store", text)

    def test_no_video_watcher_corrupts_cliphist(self):
        # cliphist stores non-image binary data as raw text; a
        # `wl-paste --type video --watch cliphist store` watcher would
        # poison its line-based list with MP4 bytes.
        text = read("scripts/hyprland/patch-clipboard-watchers.py")
        self.assertNotIn("--type video", text)

    def test_cliphist_service_knows_video_and_image_files(self):
        text = read("services/Cliphist.qml")
        for symbol in ("entryIsVideo", "entryVideoPath", "entryIsImageFile",
                       "entryImagePath", "entryFilePath"):
            self.assertIn(symbol, text)
        # Re-copying a video history entry copies the file as text/uri-list.
        self.assertIn("wl-copy --type text/uri-list", text)

    def test_preview_surfaces_use_media_widget(self):
        widget = read("modules/common/widgets/CliphistMedia.qml")
        self.assertIn("ffmpeg", widget)   # poster frame extraction
        self.assertIn("play_circle", widget)  # playable overlay
        self.assertIn("mpv", widget)
        self.assertIn("CliphistMedia", read("modules/ii/overview/ClipboardPopover.qml"))
        self.assertIn("CliphistMedia", read("modules/ii/overview/SearchItem.qml"))
        self.assertIn("entryIsVideo", read("modules/ii/overview/ClipboardPopover.qml"))

    def test_launcher_search_names_and_can_play_videos(self):
        text = read("services/LauncherSearch.qml")
        self.assertIn("entryIsVideo", text)
        self.assertIn("entryVideoPath", text)
        self.assertIn('"Play"', text)


if __name__ == "__main__":
    unittest.main()
