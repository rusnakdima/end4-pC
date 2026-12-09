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

    def test_user_write_requires_a_completed_layer_apply(self):
        start = self.config.index("function writeUserOverrides()")
        body = self.config[start:self.config.index("\n    }", start)]
        self.assertIn("root.mergedApplied", body,
                      "a stale adapter must not be diffed into the user file")
        self.assertLess(body.index("root.mergedApplied"),
                        body.index("Layers.diffFromSystem"),
                        "the guard must run before the diff")

    def test_dynamic_keybind_maps_are_applied_wholesale(self):
        # overrides/seriesOverrides are `property var` maps with user-defined
        # keys. Merging them key by key would drop every new override.
        start = self.config.index("function applyValues(")
        body = self.config[start:self.config.index("\n    }", start)]
        self.assertIn('"keybinds.overrides"', body)
        self.assertIn('"keybinds.seriesOverrides"', body)
        self.assertIn("wholesale.includes(path)", body)

    def test_the_apply_clears_and_the_reload_rearms_the_write_guard(self):
        self.assertIn("root.mergedApplied = false", self.config)
        self.assertIn(
            "root.mergedApplied = root.layersInitialised",
            self.config,
            "the persisted merged.json load must not arm user-file writes")
        self.assertIn("!applyTimer.running", self.config)
        self.assertIn("!mergedReloadTimer.running", self.config)

    def test_ready_is_published_only_after_the_merged_layer_is_applied(self):
        # `ready` drives one-shot consumers (the compositor apply, the
        # keyboard backlight). If it flips on the first load of the persisted
        # merged.json, those consumers latch the pre-merge tree and a later
        # user layer never reaches them.
        match = re.search(r"FileView \{\n        id: mergedView\n(.*?)\n    \}",
                          self.config, re.S)
        self.assertIsNotNone(match, "mergedView FileView block not found")
        loaded = re.search(r"onLoaded: \{(.*?)\n        \}", match.group(1), re.S)
        self.assertIsNotNone(loaded, "mergedView.onLoaded block not found")
        body = loaded.group(1)
        self.assertNotIn("root.ready = true", body,
                         "ready must not be armed by an arbitrary file load")
        self.assertIn("root.ready = root.mergedApplied", body)
        self.assertLess(body.index("root.mergedApplied ="),
                        body.index("root.ready = root.mergedApplied"),
                        "ready must be derived from the merged-applied flag")

    def test_layers_initialise_even_when_the_system_defaults_are_absent(self):
        start = self.config.index("function applyLayers()")
        body = self.config[start:self.config.index("\n    }", start)]
        self.assertIn("root.systemReady", body)
        self.assertNotIn("Object.keys(root.systemTree).length > 0", body,
                         "an empty system layer must still count as read")
        # Both outcomes of the system file read must mark the layer as read.
        system_view = re.search(r"FileView \{\n        id: systemView\n(.*?)\n    \}",
                                self.config, re.S).group(1)
        for handler in ("onLoaded", "onLoadFailed"):
            block = re.search(handler + r": \{(.*?)\n        \}", system_view, re.S)
            self.assertIsNotNone(block, "systemView." + handler + " block not found")
            self.assertIn("root.systemReady = true", block.group(1))

    def test_the_hosted_suite_uses_a_disposable_config_root(self):
        runner = (REPO / "tests/run-shell-tests.sh").read_text()
        self.assertIn("END4PC_CONFIG_ROOT", runner)
        self.assertIn("mktemp -d", runner)
        self.assertIn("user-overrides.json", runner)
        harness = (REPO / "tests/shell-tests/shell.qml").read_text()
        self.assertIn("END4PC_CONFIG_ROOT", harness)
        self.assertIn("refusing to run the hosted suite against the live config",
                      harness)

    def test_runtime_marker_values_are_not_written_to_typed_defaults(self):
        apply_values = re.search(
            r"function applyValues\(tree, prefix\) \{(.*?)\n    \}", self.config, re.S)
        self.assertIsNotNone(apply_values, "applyValues function not found")
        body = apply_values.group(1)
        self.assertIn("@runtime:", body)
        self.assertIn("startsWith", body)
        self.assertLess(body.index("@runtime:"), body.index("root.setNestedValue("),
                        "markers must be skipped before setNestedValue")
