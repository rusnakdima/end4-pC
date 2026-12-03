#!/usr/bin/env python3
"""Static checks for the layered config file wiring."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class ConfigPrecedenceTests(unittest.TestCase):
    def setUp(self):
        self.config = (REPO / "modules/common/Config.qml").read_text()
        self.dirs = (REPO / "modules/common/Directories.qml").read_text()

    @staticmethod
    def _user_view_block(config):
        match = re.search(r"FileView \{\n        id: userView\n(.*?)\n    \}", config, re.S)
        if match is None:
            raise AssertionError("userView FileView block not found")
        return match.group(1)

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

    def test_corrupt_user_json_is_backed_up_before_fallback(self):
        user_view = self._user_view_block(self.config)
        loaded = re.search(r"onLoaded: \{(.*?)\n        \}", user_view, re.S)
        self.assertIsNotNone(loaded, "userView.onLoaded block not found")
        body = loaded.group(1)
        self.assertIn("-corrupt.json", body,
                      "a corrupt user JSON must be copied to a corrupt backup")
        self.assertIn("Quickshell.execDetached", body)
        self.assertIn("cp", body)
        self.assertLess(body.index("execDetached"), body.index("root.userTree = {}"),
                        "the raw file must be backed up before falling back to {}")

    def test_user_reload_suppression_cleared_on_failure(self):
        user_view = self._user_view_block(self.config)
        failed = re.search(r"onLoadFailed: error => \{(.*?)\n        \}", user_view, re.S)
        self.assertIsNotNone(failed, "userView.onLoadFailed block not found")
        self.assertIn("root.suppressUserReload = false", failed.group(1),
                      "a failed suppressed write must not freeze user reloads")

    def test_runtime_marker_values_are_not_written_to_typed_defaults(self):
        apply_values = re.search(
            r"function applyValues\(tree, prefix\) \{(.*?)\n    \}", self.config, re.S)
        self.assertIsNotNone(apply_values, "applyValues function not found")
        body = apply_values.group(1)
        self.assertIn("@runtime:", body)
        self.assertIn("startsWith", body)
        self.assertLess(body.index("@runtime:"), body.index("root.setNestedValue("),
                        "markers must be skipped before setNestedValue")
