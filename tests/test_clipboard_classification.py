#!/usr/bin/env python3
"""Offline tests for strict clipboard path/command classification."""

import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER_PATH = REPO / "scripts" / "super_menu_helper.py"

spec = importlib.util.spec_from_file_location("super_menu_helper", HELPER_PATH)
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)


class ClipboardClassificationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.bindir = self.root / "bin"
        self.bindir.mkdir()
        executable = self.bindir / "nvim"
        executable.write_text("")
        executable.chmod(0o755)
        self.home = self.root / "home"
        (self.home / "Documents").mkdir(parents=True)

        self.saved_path = os.environ.get("PATH")
        self.saved_home_env = os.environ.get("HOME")
        self.saved_home = helper.HOME
        os.environ["PATH"] = str(self.bindir)
        os.environ["HOME"] = str(self.home)
        helper.HOME = str(self.home)

    def tearDown(self):
        if self.saved_path is None:
            os.environ.pop("PATH", None)
        else:
            os.environ["PATH"] = self.saved_path
        if self.saved_home_env is None:
            os.environ.pop("HOME", None)
        else:
            os.environ["HOME"] = self.saved_home_env
        helper.HOME = self.saved_home
        self.tmp.cleanup()

    def test_plain_text_has_no_action(self):
        texts = ["hello", "some words", "hello world", "just a sentence."]
        result = helper.classify_clipboard_texts(texts)
        for text in texts:
            self.assertEqual(result[text]["kind"], "", f"{text!r} must not offer an action")

    def test_installed_command_is_command(self):
        text = "nvim ~/Documents"
        self.assertEqual(helper.classify_clipboard_texts([text])[text], {"kind": "command"})

    def test_existing_directory_is_path(self):
        path = str(self.home / "Documents")
        self.assertEqual(
            helper.classify_clipboard_texts([path])[path],
            {"kind": "path", "isDir": True},
        )

    def test_tilde_directory_is_path(self):
        self.assertEqual(
            helper.classify_clipboard_texts(["~/Documents"])["~/Documents"],
            {"kind": "path", "isDir": True},
        )

    def test_nonexistent_path_is_not_action(self):
        text = "/definitely/not/a/real/path"
        self.assertEqual(helper.classify_clipboard_texts([text])[text]["kind"], "")

    def test_multiline_and_empty_are_ignored(self):
        result = helper.classify_clipboard_texts(["", "one\ntwo"])
        self.assertEqual(result[""]["kind"], "")
        self.assertEqual(result["one\ntwo"]["kind"], "")


if __name__ == "__main__":
    unittest.main()
