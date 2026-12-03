#!/usr/bin/env python3
"""The shared hypr-persist deploy helper used by install.sh and sync.sh."""

import pathlib
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]
HELPER = REPO / "scripts" / "hypr-session-restore" / "deploy.sh"


class DeployHelperTests(unittest.TestCase):
    def setUp(self):
        if not HELPER.exists():
            self.fail("deploy helper is missing: %s" % HELPER)
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = pathlib.Path(self.tmp.name)
        self.execs = self.home / ".config/hypr/hyprland/execs.lua"
        self.execs.parent.mkdir(parents=True)
        self.execs.write_text('hl.exec_cmd("some-app")\n')
        self.toml = self.home / ".config/hypr/hypr-persist.toml"

    def run_helper(self, *args):
        return subprocess.run([
            str(HELPER),
            "--source-dir", str(REPO),
            "--target-home", str(self.home),
            "--target-user", "dmitriy",
            *args,
        ], text=True, capture_output=True)

    def test_adds_autostart_and_seeds_config(self):
        result = self.run_helper()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('hl.exec_cmd("hypr-persist")', self.execs.read_text())
        self.assertIn('hl.exec_cmd("some-app")', self.execs.read_text())
        self.assertIn("restore_on_start = true", self.toml.read_text())

    def test_second_run_is_byte_identical(self):
        self.run_helper()
        first_execs = self.execs.read_text()
        first_toml = self.toml.read_text()
        result = self.run_helper()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.execs.read_text(), first_execs)
        self.assertEqual(self.toml.read_text(), first_toml)

    def test_dry_run_writes_nothing(self):
        result = self.run_helper("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(self.toml.exists())
        self.assertNotIn("hypr-persist", self.execs.read_text())
        self.assertIn("would", result.stdout.lower())

    def test_missing_execs_file_only_warns(self):
        self.execs.unlink()
        result = self.run_helper()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("WARN", result.stderr)
        self.assertTrue(self.toml.exists())

    def test_existing_config_is_not_overwritten(self):
        self.toml.write_text("# my settings\n")
        self.run_helper()
        self.assertEqual(self.toml.read_text(), "# my settings\n")


if __name__ == "__main__":
    unittest.main()
