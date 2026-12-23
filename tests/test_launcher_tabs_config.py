#!/usr/bin/env python3
"""Static wiring checks for global search tab configuration and settings."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class TabConfigTests(unittest.TestCase):
    def test_config_exposes_tab_options(self):
        text = source("modules/common/Config.qml")
        for needle in (
            "property JsonObject tabs",
            'property string defaultCategory: "all"',
            'property list<string> enabledCategories: ["apps", "links", "commands", "emojis", "clipboard", "folders", "media", "settings"]',
            "property bool linksInAll: false",
            "property list<string> folders: []",
        ):
            self.assertIn(needle, text)

    def test_settings_has_search_content_section(self):
        text = source("modules/ii/settings/pages/SpotlightConfig.qml")
        self.assertIn('Translation.tr("Search content")', text)
        self.assertIn("Config.options.search.tabs.linksInAll", text)
        self.assertIn("Config.options.search.tabs.defaultCategory", text)

    def test_settings_exposes_existing_omni_flags(self):
        text = source("modules/ii/settings/pages/SpotlightConfig.qml")
        for flag in (
            "Config.options.search.omni.enableBrowserHistory",
            "Config.options.search.omni.enableDirectUrl",
            "Config.options.search.omni.enableFileSearch",
            "Config.options.search.omni.enableSpotify",
        ):
            self.assertIn(flag, text)

    def test_settings_toggles_new_categories(self):
        text = source("modules/ii/settings/pages/SpotlightConfig.qml")
        for category in ("emojis", "clipboard", "settings"):
            self.assertIn(f'setCategoryEnabled("{category}", checked)', text)


if __name__ == "__main__":
    unittest.main()
