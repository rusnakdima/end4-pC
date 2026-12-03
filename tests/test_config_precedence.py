#!/usr/bin/env python3
"""Static checks for the layered config file wiring."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class ConfigPrecedenceTests(unittest.TestCase):
    def setUp(self):
        self.config = (REPO / "modules/common/Config.qml").read_text()
        self.dirs = (REPO / "modules/common/Directories.qml").read_text()

    def test_three_config_file_views_are_wired(self):
        self.assertIn("id: systemView", self.config)
        self.assertIn("id: userView", self.config)
        self.assertIn("id: mergedView", self.config)
        self.assertIn("Layers.deepMerge", self.config)
        self.assertIn("Layers.diffFromSystem", self.config)

    def test_paths_are_separate_and_overridable(self):
        for token in ("userOverridePath", "mergedConfigPath", "legacyConfigPath",
                      "systemDefaultsPath", "END4PC_CONFIG_ROOT"):
            self.assertIn(token, self.dirs)

    def test_legacy_migration_is_guarded(self):
        self.assertIn("needMigration", self.config)
        self.assertIn("root.migrating", self.config)
        self.assertIn("applyTimer.stop()", self.config)
