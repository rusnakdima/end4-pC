#!/usr/bin/env python3
"""Media results carry a path, not an inline-preview kind."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class MediaResultFieldTests(unittest.TestCase):
    def test_result_has_no_media_kind(self):
        self.assertNotIn("mediaKind", source("modules/common/models/LauncherSearchResult.qml"))

    def test_media_factory_sets_path_only(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("rawValue: item.path", text)
        self.assertNotIn("mediaKind: item.kind", text)


if __name__ == "__main__":
    unittest.main()
