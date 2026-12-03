#!/usr/bin/env python3
"""Settings search must rank exact config-path matches above labels."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class SettingsSearchPathTests(unittest.TestCase):
    def setUp(self):
        self.index = (REPO / "services/SettingsSearchIndex.qml").read_text()
        self.catalog = (REPO / "services/SettingsOptionCatalogData.qml").read_text()
        self.generator = (REPO / "scripts/generate-settings-option-catalog.py").read_text()

    def test_exact_path_match_outranks_labels(self):
        self.assertIn("path.toLowerCase() === queryText", self.index)
        self.assertIn("score = Math.max(score, 200)", self.index)

    def test_catalog_carries_open_with_paths(self):
        for key in ("folders", "files", "images", "video", "audio"):
            self.assertIn(f'path: "search.openWith.{key}"', self.catalog)

    def test_generator_has_path_overrides_support(self):
        self.assertIn("OVERRIDES_FILE", self.generator)
        self.assertIn("pathOverrides", self.generator)

    def test_tree_uses_the_flat_search_as_its_only_hit_source(self):
        self.assertIn("function searchTree(", self.index)
        self.assertIn("root.search(query, limit, includeKeybinds)", self.index)


if __name__ == "__main__":
    unittest.main()
