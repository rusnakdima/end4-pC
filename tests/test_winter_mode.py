#!/usr/bin/env python3
"""Static contract tests for winter mode."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(rel):
    return (REPO / rel).read_text(encoding="utf-8")


class WinterStateTest(unittest.TestCase):
    def test_persistent_state_exists(self):
        text = source("modules/common/Persistent.qml")
        block = re.search(r"property JsonObject winter: JsonObject \{(.*?)\n            \}", text, re.S)
        self.assertIsNotNone(block)
        self.assertIn("property bool enable: false", block.group(1))
        self.assertIn('property string season: "auto"', block.group(1))


class WinterOverlayTest(unittest.TestCase):
    def overlay(self):
        return source("modules/ii/utilities/WinterSnow.qml")

    def test_overlay_is_click_through(self):
        text = self.overlay()
        for needle in ("mask: Region { item: null }",
                       "WlrLayershell.keyboardFocus: WlrKeyboardFocus.None",
                       "WlrLayershell.layer: WlrLayer.Overlay"):
            self.assertIn(needle, text)

    def test_overlay_only_exists_while_winter_is_on(self):
        text = self.overlay()
        self.assertIn("active: Persistent.states.winter.enable", text)
        self.assertIn("ParticleSystem", text)
        self.assertIn("ImageParticle", text)

    def test_overlay_covers_every_screen(self):
        self.assertIn("model: Quickshell.screens", self.overlay())

    def test_overlay_uses_all_seasonal_assets(self):
        text = self.overlay()
        for asset in ("assets/icons/snowflake-symbolic.svg",
                      "assets/icons/petal-symbolic.svg",
                      "assets/icons/firefly-symbolic.svg",
                      "assets/icons/leaf-symbolic.svg"):
            self.assertIn(asset, text)

    def test_flakes_fade_with_the_builtin_effect(self):
        # The custom affector computed progress from the particle's birth
        # time, which emptied the screen after one lifespan.
        text = self.overlay()
        self.assertIn("entryEffect: ImageParticle.Fade", text)
        self.assertNotIn("onAffectParticles", text)

    def test_both_families_load_the_overlay(self):
        for family in ("panelFamilies/IllogicalImpulseFamily.qml",
                       "panelFamilies/WaffleFamily.qml"):
            self.assertIn("PanelLoader { component: WinterSnow", source(family))


class WinterConfigTest(unittest.TestCase):
    def test_config_and_defaults_share_the_option(self):
        import json
        self.assertIn("property bool showWinterToggle: true", source("modules/common/Config.qml"))
        self.assertIs(json.loads(source("defaults/system-config.json"))
                      ["bar"]["utilButtons"]["showWinterToggle"], True)

    def test_every_settings_surface_exposes_the_option(self):
        self.assertIn("barOptions.utilButtons.showWinterToggle",
                      source("modules/ii/settings/pages/ToolsConfig.qml"))
        self.assertIn('"tools:Winter mode": root.optionSwitch("bar.utilButtons.showWinterToggle")',
                      source("services/SettingsQuickControls.qml"))

    def test_label_is_translated(self):
        self.assertIn('"Winter mode": "Winter mode"', source("translations/en_US.json"))


class WinterToggleTest(unittest.TestCase):
    def buttons(self):
        return source("modules/ii/bar/UtilButtons.qml")

    def test_button_toggles_and_uses_seasonal_icon(self):
        text = self.buttons()
        self.assertIn("Persistent.states.winter.enable = !Persistent.states.winter.enable", text)
        self.assertIn("GlobalStates.seasonIcon", text)

    def test_button_stays_visible_while_winter_is_on(self):
        self.assertIn("Config.options.bar.utilButtons.showWinterToggle || Persistent.states.winter.enable",
                      self.buttons())

    def test_legacy_variant_exists(self):
        self.assertIn("legacyWinter", self.buttons())


class WinterIpcTest(unittest.TestCase):
    def test_month_based_season_helpers_exist(self):
        text = source("GlobalStates.qml")
        self.assertIn("function seasonForMonth(month)", text)
        self.assertIn("readonly property string activeSeason:", text)
        self.assertIn("readonly property string seasonIcon:", text)
        for icon in ('"ac_unit"', '"local_florist"', '"wb_sunny"', '"eco"'):
            self.assertIn(icon, text)

    def test_ipc_toggle_and_season_controls_exist(self):
        text = source("GlobalStates.qml")
        block = re.search(r'target: "winter"(.*?\n    \})', text, re.S)
        self.assertIsNotNone(block)
        self.assertIn("Persistent.states.winter.enable = !Persistent.states.winter.enable",
                      block.group(1))
        self.assertIn("function set(season: string): void", block.group(1))
        self.assertIn("function cycle(): void", block.group(1))


if __name__ == "__main__":
    unittest.main()
