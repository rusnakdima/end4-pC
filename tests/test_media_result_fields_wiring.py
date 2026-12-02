#!/usr/bin/env python3
"""Static wiring checks for media result fields."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class MediaResultFieldTests(unittest.TestCase):
    def test_result_has_media_kind(self):
        self.assertIn('property string mediaKind: ""',
                      source("modules/common/models/LauncherSearchResult.qml"))

    def test_media_factory_sets_fields(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("rawValue: item.path", text)
        self.assertIn("mediaKind: item.kind", text)


if __name__ == "__main__":
    unittest.main()
