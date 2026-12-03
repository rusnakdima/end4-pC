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
        self.env = dict(os.environ)
        self.env["HYPERSIST_SESSION_DIR"] = str(self.sessions)
        if not HELPER.exists():
            self.fail("session helper is missing: %s" % HELPER)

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
