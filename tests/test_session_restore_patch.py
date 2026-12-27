#!/usr/bin/env python3
"""Hyprland execs.lua must start hypr-persist once per Hyprland start.

The daemon must live inside `hl.on("hyprland.start", ...)`. A top-level
`hl.exec_cmd` runs on every Hyprland config reload, which would spawn a new
hypr-persist daemon every time the theme reloads the config.
"""

import importlib.machinery
import importlib.util
import pathlib
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]
SCRIPT = REPO / "scripts" / "hyprland" / "patch-session-restore.py"

DAEMON_LINE = ('hl.exec_cmd("bash " .. HOME .. '
               '"/.config/quickshell/end4-pC/scripts/hypr-session-restore/'
               'sessionctl.sh start-daemon")')
OLD_DAEMON_LINE = 'hl.exec_cmd("hypr-persist")'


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

    def assert_started_once_in_start_handler(self, text):
        self.assertEqual(text.count(DAEMON_LINE), 1, text)
        start = text.find('hl.on("hyprland.start", function()')
        self.assertNotEqual(start, -1, "the daemon must be registered at Hyprland start")

        # Find the matching end of the start handler. The generated block has
        # no nested function; scanning for the first `end)` after the handler
        # is enough for both the generated block and the theme's execs.lua.
        end = text.find("end)", start)
        self.assertNotEqual(end, -1, text)
        self.assertIn(DAEMON_LINE, text[start:end])

    def test_adds_the_daemon_inside_a_start_handler(self):
        patched, changes = self.patch.patch('hl.exec_cmd("some-app")\n')
        self.assertEqual(changes, 1)
        self.assert_started_once_in_start_handler(patched)
        self.assertIn('hl.exec_cmd("some-app")', patched)

    def test_migrates_the_legacy_top_level_line_into_a_start_handler(self):
        original = (
            "-- end4-pC: session restore — reopen the last workspace layout on login.\n"
            'hl.exec_cmd("hypr-persist")\n'
        )
        patched, changes = self.patch.patch(original)
        self.assertEqual(changes, 1)
        self.assert_started_once_in_start_handler(patched)
        # The old top-level invocation must not survive next to the new one.
        self.assertNotIn(OLD_DAEMON_LINE, patched)

    def test_second_apply_changes_nothing(self):
        patched, _ = self.patch.patch('hl.exec_cmd("some-app")\n')
        again, changes = self.patch.patch(patched)
        self.assertEqual(changes, 0)
        self.assertEqual(again, patched)

    def test_enables_a_commented_out_daemon_line_inside_the_start_handler(self):
        patched, changes = self.patch.patch('-- hl.exec_cmd("hypr-persist")\n')
        self.assertEqual(changes, 1)
        self.assert_started_once_in_start_handler(patched)
        self.assertNotIn('-- hl.exec_cmd("hypr-persist")', patched)

    def test_existing_active_line_with_arguments_is_not_duplicated(self):
        original = 'hl.exec_cmd("hypr-persist --config /tmp/custom.toml")\n'
        patched, changes = self.patch.patch(original)
        self.assertEqual(changes, 0)
        self.assertEqual(patched, original)

    def test_inhibit_starts_before_the_daemon(self):
        patched, changes = self.patch.patch('hl.exec_cmd("some-app")\n')
        self.assertEqual(changes, 1)
        self.assertIn("sessionctl.sh inhibit-start", patched)
        self.assertLess(patched.index("sessionctl.sh inhibit-start"),
                        patched.index(DAEMON_LINE))

    def test_reconcile_is_detached_not_an_hl_timer(self):
        # Hyprland 0.57 cancels Lua timers on hyprctl reload; the login
        # reconcile must survive a reload, so it is a plain sleep+exec_cmd.
        patched, changes = self.patch.patch('hl.exec_cmd("some-app")\n')
        self.assertEqual(changes, 1)
        self.assertNotIn("hl.timer", patched)
        self.assertIn("sleep 4 && bash", patched)
        self.assertIn("sessionctl.sh reconcile", patched)

    def test_block_without_the_inhibit_line_is_upgraded(self):
        patched, _ = self.patch.patch("-- user\n")
        old = patched.replace("inhibit-start", "old-inhibit")
        upgraded, changes = self.patch.patch(old)
        self.assertEqual(changes, 1)
        self.assertIn("sessionctl.sh inhibit-start", upgraded)
        self.assertNotIn("old-inhibit", upgraded)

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
