#!/usr/bin/env python3
"""Offline unit tests for the launcher completion source in super_menu_helper.py."""

import contextlib
import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER_PATH = REPO / "scripts" / "super_menu_helper.py"

spec = importlib.util.spec_from_file_location("super_menu_helper", HELPER_PATH)
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)


class CompletionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.bindir = self.root / "bin"
        self.bindir.mkdir()
        for name in ("nvim", "nano", "nmcli", "notify-send"):
            path = self.bindir / name
            path.write_text("")
            path.chmod(0o755)
        self.home = self.root / "home"
        (self.home / "Documents").mkdir(parents=True)

        self.saved_path = os.environ.get("PATH")
        self.saved_home = helper.HOME
        os.environ["PATH"] = str(self.bindir)
        helper.HOME = str(self.home)
        helper._COMPLETION_PATH_CACHE.clear()

    def tearDown(self):
        if self.saved_path is None:
            os.environ.pop("PATH", None)
        else:
            os.environ["PATH"] = self.saved_path
        helper.HOME = self.saved_home
        helper._COMPLETION_PATH_CACHE.clear()
        self.tmp.cleanup()

    def add_executables(self, names):
        for name in names:
            path = self.bindir / name
            path.write_text("")
            path.chmod(0o755)
        helper._COMPLETION_PATH_CACHE.clear()

    def test_single_word_completes_whole_query(self):
        result = helper.complete("nvi")
        self.assertEqual(result["token"], "nvi")
        self.assertEqual(result["start"], 0)
        self.assertEqual(result["end"], 3)
        self.assertEqual(result["prefix"], "")
        self.assertEqual([s["text"] for s in result["suggestions"]], ["nvim"])

    def test_last_token_only(self):
        result = helper.complete("nvim ~/Do")
        self.assertEqual(result["token"], "~/Do")
        self.assertEqual(result["start"], 5)
        self.assertEqual(result["end"], 9)
        self.assertTrue(result["suggestions"])
        self.assertTrue(all(s["kind"] == "path" for s in result["suggestions"]))
        self.assertEqual(result["suggestions"][0]["text"], "~/Documents/")

    def test_at_most_five_suggestions(self):
        self.add_executables([f"nv{i}" for i in range(8)])
        self.assertEqual(len(helper.complete("nv")["suggestions"]), 5)

    def test_shell_prefix_is_separate(self):
        result = helper.complete("$nvi")
        self.assertEqual(result["prefix"], "$")
        self.assertEqual(result["start"], 1)
        self.assertEqual([s["text"] for s in result["suggestions"]], ["nvim"])

    def test_no_match(self):
        self.assertEqual(helper.complete("zzzznotfound")["suggestions"], [])

    def test_empty_query(self):
        self.assertEqual(helper.complete("")["suggestions"], [])

    def test_main_dispatch(self):
        saved_argv = sys.argv
        sys.argv = ["super_menu_helper.py", "complete", "nvi"]
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out):
                helper.main()
        finally:
            sys.argv = saved_argv
        self.assertEqual(json.loads(out.getvalue()), helper.complete("nvi"))

    def test_each_suggestion_carries_offsets(self):
        for query, start, end, prefix in (("nvi", 0, 3, ""), ("$nvi", 1, 4, "$"), ("nvim ~/Do", 5, 9, "")):
            result = helper.complete(query)
            self.assertTrue(result["suggestions"])
            for suggestion in result["suggestions"]:
                self.assertEqual(suggestion["start"], start, query)
                self.assertEqual(suggestion["end"], end, query)
                self.assertEqual(suggestion["prefix"], prefix, query)

    def test_shortest_match_ranks_first_and_fits_cap(self):
        self.add_executables([
            "nvidia-bug-report.sh", "nvidia-cuda-mps-control", "nvidia-debugdump",
            "nvidia-modprobe", "nvtop",
        ])
        result = helper.complete("nvi")
        self.assertEqual(len(result["suggestions"]), 5)
        self.assertEqual(result["suggestions"][0]["text"], "nvim")

    def test_exact_command_name_is_suggested(self):
        result = helper.complete("nvim")
        self.assertEqual(result["suggestions"][0]["text"], "nvim")

    def test_cli_payload_suggestions_carry_offsets(self):
        out = subprocess.run(
            [sys.executable, str(HELPER_PATH), "complete", "$nvi"],
            check=True, capture_output=True, text=True,
        ).stdout
        payload = json.loads(out)
        self.assertTrue(payload["suggestions"])
        for suggestion in payload["suggestions"]:
            self.assertEqual(suggestion["start"], 1)
            self.assertEqual(suggestion["prefix"], "$")


if __name__ == "__main__":
    unittest.main()
