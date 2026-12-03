#!/usr/bin/env python3
"""Hyprland execs.lua must start hypr-persist exactly once, idempotently."""

import importlib.machinery
import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]
SCRIPT = REPO / "scripts" / "hyprland" / "patch-session-restore.py"


def load_patch():
    loader = importlib.machinery.SourceFileLoader("patch_session_restore", str(SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class ExecsPatchTests(unittest.TestCase):
    def setUp(self):
        if not SCRIPT.exists():
            self.fail("session restore patch script is missing: %s" % SCRIPT)
        self.patch = load_patch()

    def test_adds_the_daemon_exec_to_a_plain_config(self):
        original = 'hl.exec_cmd("some-app")\n'
        patched, changes = self.patch.patch(original)
        self.assertEqual(changes, 1)
        self.assertIn('hl.exec_cmd("hypr-persist")', patched)
        self.assertIn('hl.exec_cmd("some-app")', patched)

    def test_second_apply_changes_nothing(self):
        patched, _ = self.patch.patch('hl.exec_cmd("some-app")\n')
        again, changes = self.patch.patch(patched)
        self.assertEqual(changes, 0)
        self.assertEqual(again, patched)

    def test_enables_a_commented_out_daemon_line(self):
        patched, changes = self.patch.patch('-- hl.exec_cmd("hypr-persist")\n')
        self.assertEqual(changes, 1)
        self.assertIn('hl.exec_cmd("hypr-persist")', patched)
        self.assertNotIn('-- hl.exec_cmd("hypr-persist")', patched)

    def test_existing_active_line_with_arguments_is_not_duplicated(self):
        original = 'hl.exec_cmd("hypr-persist --config /tmp/custom.toml")\n'
        patched, changes = self.patch.patch(original)
        self.assertEqual(changes, 0)
        self.assertEqual(patched, original)

    def test_cli_patch_is_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            conf = pathlib.Path(tmp) / "execs.lua"
            conf.write_text('hl.exec_cmd("some-app")\n')
            first = subprocess.run([str(SCRIPT), "--file", str(conf)],
                                   text=True, capture_output=True)
            self.assertEqual(first.returncode, 0, first.stderr)
            after_first = conf.read_text()
            second = subprocess.run([str(SCRIPT), "--file", str(conf)],
                                    text=True, capture_output=True)
            self.assertEqual(second.returncode, 0, second.stderr)
            self.assertEqual(conf.read_text(), after_first)
            self.assertIn("already", second.stdout.lower())


if __name__ == "__main__":
    unittest.main()
