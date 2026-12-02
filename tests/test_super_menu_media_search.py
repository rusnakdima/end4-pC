#!/usr/bin/env python3
"""Offline unit tests for local media search in super_menu_helper.py."""

import contextlib
import importlib.util
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[1]
HELPER_PATH = REPO / "scripts" / "super_menu_helper.py"

spec = importlib.util.spec_from_file_location("super_menu_helper", HELPER_PATH)
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)


class MediaSearchTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.pictures = self.root / "Pictures"
        self.videos = self.root / "Videos"
        self.music = self.root / "Music"
        for folder in (self.pictures, self.videos, self.music):
            folder.mkdir(parents=True)
        (self.pictures / "photo.png").write_text("")
        (self.videos / "clip.mp4").write_text("")
        (self.music / "song.mp3").write_text("")
        (self.pictures / "notes.txt").write_text("")
        self.saved_home = helper.HOME
        helper.HOME = str(self.root)

    def tearDown(self):
        helper.HOME = self.saved_home
        self.tmp.cleanup()

    def paths(self, query, **kwargs):
        return [entry["path"] for entry in helper.media_search(query, **kwargs)]

    def test_kind_by_extension(self):
        image = helper.media_search("photo")
        video = helper.media_search("clip")
        audio = helper.media_search("song")
        self.assertEqual(len(image), 1)
        self.assertEqual(image[0]["kind"], "image")
        self.assertEqual(image[0]["verb"], "Open")
        self.assertFalse(image[0]["is_dir"])
        self.assertEqual(video[0]["kind"], "video")
        self.assertEqual(audio[0]["kind"], "audio")
        self.assertNotIn(str(self.pictures / "notes.txt"), self.paths("notes"))

    def test_query_match_and_empty_query(self):
        self.assertIn(str(self.pictures / "photo.png"), self.paths("pho"))
        self.assertEqual(helper.media_search(""), [])

    def test_explicit_folders(self):
        self.assertIn(str(self.pictures / "photo.png"),
                      self.paths("photo", folders=[str(self.pictures)], limit=5))
        empty = self.root / "Empty"
        empty.mkdir()
        self.assertEqual(helper.media_search("photo", folders=[str(empty)]), [])

    def test_limit_and_dedupe(self):
        for index in range(8):
            (self.pictures / f"dupe-{index}.jpg").write_text("")
        paths = self.paths("dupe", limit=3)
        self.assertEqual(len(paths), 3)
        self.assertEqual(len(set(paths)), 3)

    def test_fallback_without_fd(self):
        with mock.patch.object(helper.shutil, "which", return_value=None):
            self.assertIn(str(self.pictures / "photo.png"), self.paths("photo"))

    def test_main_dispatch(self):
        argv = ["super_menu_helper.py", "media-search", "photo", "[]", "5"]
        with mock.patch.object(helper.sys, "argv", argv), contextlib.redirect_stdout(io.StringIO()) as out:
            helper.main()
        self.assertEqual(out.getvalue().strip(),
                         json.dumps(helper.media_search("photo", [], 5), ensure_ascii=False))


if __name__ == "__main__":
    unittest.main()
