#!/usr/bin/env python3
"""The installer must keep runtime state and always produce the bridge JSON."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def function_body(text: str, name: str) -> str:
    start = text.index(f"{name}()")
    end = text.index("\n}\n", start)
    return text[start:end]


class InstallQsDeployTests(unittest.TestCase):
    def setUp(self):
        self.install = (REPO / "install.sh").read_text(encoding="utf-8")

    def test_qs_deploy_rsync_keeps_runtime_state_and_user_layer(self):
        """--delete must not eat state/ (bridge JSON) or .sync/ (user layer)."""
        body = function_body(self.install, "install_qs_config")
        for excluded in ("/state/", "/.sync/", "/.superpowers/",
                         "/verification_complete.txt", "/.backup-*/"):
            with self.subTest(excluded=excluded):
                self.assertIn(f"--exclude '{excluded}'", body)

    def test_keybind_generation_does_not_depend_on_sudoers(self):
        """root -> user switching via `sudo -u` is denied on hardened boxes."""
        body = function_body(self.install, "install_keybind_defaults")
        self.assertNotIn("sudo -u", body)
        self.assertIn("runuser -u", body)
        self.assertIn("--keybinds-only", body)

    def test_keybind_generation_verifies_the_bridge_json(self):
        """A locked session makes sync.sh exit 0 without writing; retry forced."""
        body = function_body(self.install, "install_keybind_defaults")
        self.assertIn("generated-commands.json", body)
        self.assertIn('"${sync_cmd[@]}" --force', body)


if __name__ == "__main__":
    unittest.main()
