#!/usr/bin/env python3
"""Legacy config.json readers/writers must be redirected or mirrored."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def text(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class ConfigPathRedirectTests(unittest.TestCase):
    def test_merged_config_is_mirrored_to_legacy_path(self):
        source = text("modules/common/Config.qml")
        self.assertIn("legacyOutView", source)
        self.assertIn("Directories.legacyConfigPath", source)

    def test_direct_writers_target_user_overrides(self):
        for path in ("scripts/colors/switchwall.sh", "scripts/colors/applycolor.sh",
                     "scripts/hyprland/autostart.py", "modules/ii/settings/SettingsContent.qml",
                     "scripts/ai/gemini-translate.sh", "scripts/presets.sh",
                     "scripts/tui/end4pc-ctl"):
            with self.subTest(path=path):
                self.assertIn("user-overrides.json", text(path))

    def test_backups_target_user_override_file(self):
        self.assertIn("Directories.userOverridePath", text("services/ConfigBackups.qml"))


if __name__ == "__main__":
    unittest.main()
