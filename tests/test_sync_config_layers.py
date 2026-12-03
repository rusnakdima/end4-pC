#!/usr/bin/env python3
"""sync.sh and install.sh must keep system defaults and user choices separate."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class SyncConfigLayerTests(unittest.TestCase):
    def setUp(self):
        self.sync = (REPO / "sync.sh").read_text()
        self.install = (REPO / "install.sh").read_text()

    def test_defaults_json_is_exempt_from_user_edit_layer(self):
        self.assertIn('[[ "$rel" == defaults/* ]]', self.sync)
        self.assertIn('user-overrides.json', self.sync)
        self.assertIn('--user-config', self.sync)

    def test_install_seeds_and_verifies_user_config(self):
        self.assertIn('user-overrides.json', self.install)
        self.assertIn('user-overrides.json exists', self.install)
        self.assertIn(r"printf '{}\n'", self.install)


if __name__ == "__main__":
    unittest.main()
