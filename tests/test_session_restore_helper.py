#!/usr/bin/env python3
"""Offline tests for the hypr-persist wrapper used by services/SessionRestore.qml.

No Hyprland, Quickshell or AUR install is needed: the wrapper talks to a fake
hypr-persist binary on a temp PATH and reads sessions from a temp directory.
Run with the repository test runner: tests/run-python-tests.sh
"""

import json
import os
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER = REPO / "scripts" / "hypr-session-restore" / "sessionctl.sh"


class SessionCtlTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.sessions = self.root / "sessions"
        self.sessions.mkdir()
        self.config = self.root / "hypr-persist.toml"
        self.env = dict(os.environ)
        self.env["HYPERSIST_SESSION_DIR"] = str(self.sessions)
        self.env["HYPERSIST_CONFIG"] = str(self.config)
        if not HELPER.exists():
            self.fail("session helper is missing: %s" % HELPER)

    def write_config(self, restore=True):
        self.config.write_text(
            "[general]\n"
            "save_interval = 60\n"
            "restore_on_start = %s\n"
            "settle_delay = 10\n"
            "notify = true\n"
            "\n"
            "[rules]\n"
            'exclude = ["^xdg-desktop-portal.*"]\n'
            % ("true" if restore else "false")
        )

    def run_helper(self, *args, binary=None):
        env = dict(self.env)
        if binary is not None:
            env["HYPERSIST_BIN"] = str(binary)
        return subprocess.run(
            [str(HELPER), *args], env=env, text=True, capture_output=True
        )

    def fake_binary(self):
        """A stand-in for hypr-persist that records each argv line."""
        path = self.root / "hypr-persist"
        log = self.root / "calls.log"
        path.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s\\n' \"$*\" >> " + shlex.quote(str(log)) + "\n"
        )
        path.chmod(0o755)
        return path, log

    def test_status_reports_restore_on_start_true_and_false(self):
        binary, _ = self.fake_binary()
        for value in (True, False):
            self.write_config(value)
            result = self.run_helper("status", binary=binary)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIs(json.loads(result.stdout)["restoreOnStart"], value)

    def test_set_restore_preserves_other_config_keys_and_is_idempotent(self):
        self.write_config(True)
        result = self.run_helper("set-restore", "off")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["restoreOnStart"], False)
        first = self.config.read_text()
        self.assertIn("settle_delay = 10", first)
        self.assertIn("notify = true", first)
        self.assertIn("save_interval = 60", first)
        self.assertIn('exclude = ["^xdg-desktop-portal.*"]', first)
        self.assertIn("restore_on_start = false", first)

        again = self.run_helper("set-restore", "off")
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(self.config.read_text(), first)

    def test_prepare_exit_on_saves_unnamed_session_and_sets_flag(self):
        binary, log = self.fake_binary()
        self.write_config(False)
        result = self.run_helper("prepare-exit", "on", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["restoreOnStart"], True)
        self.assertIs(payload["saved"], True)
        self.assertEqual(log.read_text(), "save\n")
        self.assertIn("restore_on_start = true", self.config.read_text())

    def test_prepare_exit_off_does_not_call_binary_and_sets_false(self):
        binary, log = self.fake_binary()
        self.write_config(True)
        result = self.run_helper("prepare-exit", "off", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["restoreOnStart"], False)
        self.assertIs(payload["saved"], False)
        self.assertFalse(log.exists(), "unchecked exit must not save")
        self.assertIn("restore_on_start = false", self.config.read_text())

    def test_prepare_exit_on_with_missing_binary_still_succeeds_with_saved_false(self):
        self.write_config(False)
        result = self.run_helper("prepare-exit", "on",
                                 binary=self.root / "does-not-exist")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["saved"], False)
        self.assertIs(payload["restoreOnStart"], True)

    def test_set_restore_reports_a_failed_config_write(self):
        blocked = self.root / "blocked"
        blocked.write_text("not a directory\n")
        env = dict(self.env)
        env["HYPERSIST_CONFIG"] = str(blocked / "config.toml")
        result = subprocess.run(
            [str(HELPER), "set-restore", "off"], env=env,
            text=True, capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIn("config", payload["error"])

    def test_prepare_exit_reports_a_failed_config_write_without_saving(self):
        binary, log = self.fake_binary()
        blocked = self.root / "blocked"
        blocked.write_text("not a directory\n")
        env = dict(self.env)
        env["HYPERSIST_CONFIG"] = str(blocked / "config.toml")
        env["HYPERSIST_BIN"] = str(binary)
        result = subprocess.run(
            [str(HELPER), "prepare-exit", "on"], env=env,
            text=True, capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIs(payload["saved"], False)
        self.assertFalse(log.exists(), "no snapshot after a failed config write")

    def test_list_returns_sorted_toml_names_without_extension(self):
        (self.sessions / "work.toml").write_text("[general]\n")
        (self.sessions / "alpha.toml").write_text("[general]\n")
        (self.sessions / "notes.txt").write_text("not a session\n")

        result = self.run_helper("list")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertEqual([s["name"] for s in payload["sessions"]], ["alpha", "work"])

    def test_default_session_dir_is_the_sessions_subdirectory(self):
        # hypr-persist writes to ~/.local/share/hypr-persist/sessions, not to
        # the parent directory. The shell menu must find those files by default.
        env = dict(self.env)
        env.pop("HYPERSIST_SESSION_DIR", None)
        env["HOME"] = str(self.root)
        default_dir = self.root / ".local/share/hypr-persist/sessions"
        default_dir.mkdir(parents=True)
        (default_dir / "work.toml").write_text("[general]\n")

        result = subprocess.run(
            [str(HELPER), "list"], env=env, text=True, capture_output=True
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            [s["name"] for s in json.loads(result.stdout)["sessions"]], ["work"]
        )

    def test_list_of_empty_directory_is_empty(self):
        result = self.run_helper("list")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["sessions"], [])

    def test_status_without_binary_reports_unavailable(self):
        result = self.run_helper("status", binary=self.root / "does-not-exist")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["available"], False)
        self.assertIn("not installed", payload["error"])

    def test_save_forwards_the_name_to_the_binary(self):
        binary, log = self.fake_binary()
        result = self.run_helper("save", "work", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertEqual((payload["ok"], payload["action"], payload["name"]),
                         (True, "save", "work"))
        self.assertEqual(log.read_text(), "save work\n")

    def test_restore_without_name_restores_the_latest_session(self):
        binary, log = self.fake_binary()
        result = self.run_helper("restore", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["action"], "restore")
        self.assertEqual(log.read_text(), "restore\n")

    def test_delete_without_name_fails_before_calling_the_binary(self):
        binary, log = self.fake_binary()
        result = self.run_helper("delete", binary=binary)
        self.assertNotEqual(result.returncode, 0)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIn("name", payload["error"])
        self.assertFalse(log.exists(), "delete must not reach the binary without a name")


if __name__ == "__main__":
    unittest.main()
