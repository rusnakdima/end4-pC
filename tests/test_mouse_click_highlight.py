#!/usr/bin/env python3
"""Static tests for the PowerToys-style mouse click ripple feature."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(rel):
    return (REPO / rel).read_text(encoding="utf-8")


class MouseClickHighlightConfigTest(unittest.TestCase):
    def test_config_and_settings_toggle_share_one_option(self):
        config = source("modules/common/Config.qml")
        tools = source("modules/ii/settings/pages/ToolsConfig.qml")
        self.assertIn("property bool mouseClickRipple: false", config)
        self.assertIn("Config.options.overlay.mouseClickRipple", tools)
        self.assertIn("Mouse click ripple", source("translations/en_US.json"))


if __name__ == "__main__":
    unittest.main()
