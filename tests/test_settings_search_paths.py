#!/usr/bin/env python3
"""Settings search must match visible words, never config paths."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class SettingsSearchPathTests(unittest.TestCase):
    def setUp(self):
        self.index = (REPO / "services/SettingsSearchIndex.qml").read_text()
        self.catalog = (REPO / "services/SettingsOptionCatalogData.qml").read_text()
        self.catalog_service = (REPO / "services/SettingsOptionCatalog.qml").read_text()
        self.generator = (REPO / "scripts/generate-settings-option-catalog.py").read_text()

    def test_config_paths_are_not_search_vocabulary(self):
        self.assertNotIn("path.toLowerCase() === queryText", self.index)
        self.assertNotIn("score = Math.max(score, 200)", self.index)
        self.assertIn("entry.searchTerms", self.index)

    def test_control_counter_never_writes_a_qml_property(self):
        # search() runs inside SettingsSidebarPane.searchTree and
        # LauncherSearch.results bindings. Writing a QML property from
        # controlFor() re-invalidates those bindings and freezes both surfaces.
        self.assertNotIn("property int controlBuildCount", self.catalog_service)
        self.assertNotIn("controlBuildCount++", self.catalog_service)
        self.assertIn("controlBuildStats", self.catalog_service)

    def test_vocabulary_excludes_config_paths(self):
        checked = 0
        for line in self.catalog.splitlines():
            if "pageId:" not in line:
                continue
            path = re.search(r'\bpath:\s*"([^"]*)"', line)
            terms = re.search(r'\bsearchTerms:\s*"([^"]*)"', line)
            self.assertIsNotNone(terms, line)
            value = terms.group(1)
            self.assertEqual(value, value.lower(), line)
            if path and path.group(1):
                self.assertNotIn(path.group(1).lower(), value, line)
                checked += 1
        self.assertGreater(checked, 100)

    def test_catalog_carries_open_with_paths(self):
        for key in ("folders", "files", "images", "video", "audio"):
            self.assertIn(f'path: "search.openWith.{key}"', self.catalog)

    def test_generator_has_path_overrides_support(self):
        self.assertIn("OVERRIDES_FILE", self.generator)
        self.assertIn("pathOverrides", self.generator)

    def test_tree_uses_the_flat_search_as_its_only_hit_source(self):
        self.assertIn("function searchTree(", self.index)
        self.assertIn("root.search(query, limit, includeKeybinds, false)", self.index)


if __name__ == "__main__":
    unittest.main()
