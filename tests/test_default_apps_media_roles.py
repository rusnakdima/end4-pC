#!/usr/bin/env python3
"""Default apps must expose media/file roles used by global search."""

import json
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class DefaultAppsMediaRolesTests(unittest.TestCase):
    def setUp(self):
        self.catalog = json.loads((REPO / "defaults/default-apps.json").read_text(encoding="utf-8"))
        self.roles = {role["id"]: role for role in self.catalog["roles"]}
        self.service = (REPO / "services/DefaultApps.qml").read_text(encoding="utf-8")

    def test_media_and_file_roles_exist(self):
        expected = {
            "folders": "folders", "files": "files", "images": "images",
            "video": "video", "audio": "audio"
        }
        for role_id, config_key in expected.items():
            with self.subTest(role=role_id):
                self.assertIn(role_id, self.roles)
                self.assertEqual(self.roles[role_id]["configKey"], config_key)
                self.assertEqual(self.roles[role_id]["bindIds"], [])

    def test_config_backed_roles_are_wired(self):
        self.assertIn("Config.options.search.openWith[role.configKey]", self.service)
        self.assertIn("role.bindIds.length === 0", self.service)


if __name__ == "__main__":
    unittest.main()
