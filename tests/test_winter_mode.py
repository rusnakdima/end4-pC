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

    def test_overlay_uses_the_snowflake_asset(self):
        self.assertIn("assets/icons/snowflake-symbolic.svg", self.overlay())

    def test_both_families_load_the_overlay(self):
        for family in ("panelFamilies/IllogicalImpulseFamily.qml",
                       "panelFamilies/WaffleFamily.qml"):
            self.assertIn("PanelLoader { component: WinterSnow", source(family))


if __name__ == "__main__":
    unittest.main()
