#!/usr/bin/env python3
"""Wiring checks for the search 'Open with' default apps."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class SearchOpenWithTests(unittest.TestCase):
    def setUp(self):
        self.config = source("modules/common/Config.qml")
        self.settings = source("modules/ii/settings/pages/SpotlightConfig.qml")
        self.engine = source("services/LauncherSearch.qml")

    def test_config_has_five_open_with_fields(self):
        block = re.search(r"property JsonObject openWith: JsonObject \{(?P<body>.*?)\n\s*\}", self.config, re.S)
        self.assertIsNotNone(block)
        for key in ("folders", "files", "images", "video", "audio"):
            self.assertIn(f"property string {key}: \"\"", block.group("body"))

    def test_settings_fields_are_debounced(self):
        for key in ("folders", "files", "images", "video", "audio"):
            with self.subTest(kind=key):
                block = re.search(
                    rf"value:\s*Config\.options\.search\.openWith\.{key}\s*\n\s*onValueChanged:\s*\{{(?P<body>.*?)\n\s*\}}",
                    self.settings,
                    re.S,
                )
                self.assertIsNotNone(block, f"no open-with field for {key}")
                self.assertIn("SaveTimer.restart()", block.group("body"))

    def test_engine_routes_every_path_open_through_the_helper(self):
        self.assertIn("function openWithCommand", self.engine)
        self.assertIn("function buildOpenArgs", self.engine)
        self.assertIn("function openSearchPath", self.engine)
        self.assertIn("root.openSearchPath(item.path, item.kind)", self.engine)
        self.assertIn('root.openSearchPath(item.path, item.is_dir ? "folders" : "files")', self.engine)
        self.assertIn('DefaultApps.commandFor("apps-4")', self.engine)


if __name__ == "__main__":
    unittest.main()
