#!/usr/bin/env python3
"""Static contract tests for the winter UI dressing (frost + snowdrift)."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(rel):
    return (REPO / rel).read_text(encoding="utf-8")


class WinterFrostTest(unittest.TestCase):
    def frost(self):
        return source("modules/common/widgets/WinterFrost.qml")

    def test_frost_is_a_native_theme_widget(self):
        text = self.frost()
        self.assertIn("import qs.modules.common", text)
        self.assertIn("Appearance.", text)

    def test_frost_follows_the_panel_corners(self):
        text = self.frost()
        for name in ("topLeftRadius", "topRightRadius", "bottomLeftRadius", "bottomRightRadius"):
            self.assertIn(name, text)

    def test_crystals_are_painted_on_the_edges(self):
        text = self.frost()
        self.assertIn("Canvas", text)
        self.assertIn("ctx.stroke()", text)

    def test_crystals_grow_from_the_corners(self):
        text = self.frost()
        self.assertIn("const crystal = (", text)
        self.assertIn("for (const corner of corners)", text)

    def test_crystals_follow_the_rounded_outline(self):
        # The visible shape of a pill is its rounded outline, not the
        # bounding box: crystals must start on the arc, and nothing may
        # paint outside the shape.
        text = self.frost()
        self.assertIn("ctx.clip()", text)
        self.assertIn("ctx.arc(", text)


class BarWinterDressingTest(unittest.TestCase):
    def test_bar_gets_the_frost_while_winter_is_on(self):
        text = source("modules/ii/bar/BarContent.qml")
        self.assertIn("WinterFrost", text)
        self.assertIn("visible: Persistent.states.winter.enable", text)

    def test_every_bar_widget_pill_gets_the_frost(self):
        # BarGroup draws the pill behind every bar widget: one frost there
        # covers each element with its own corner radii.
        text = source("modules/ii/bar/BarGroup.qml")
        self.assertIn("WinterFrost {", text)
        self.assertIn("visible: Persistent.states.winter.enable", text)


class SnowDriftTest(unittest.TestCase):
    def drift(self):
        return source("modules/common/widgets/SnowDrift.qml")

    def test_drift_settles_animatively(self):
        text = self.drift()
        self.assertIn("property real amount", text)
        self.assertIn("requestPaint()", text)

    def test_drift_is_drawn_with_a_snow_gradient(self):
        text = self.drift()
        self.assertIn("createLinearGradient", text)
        self.assertIn("#ffffff", text)


class DockWinterDressingTest(unittest.TestCase):
    def dock(self):
        return source("modules/ii/dock/Dock.qml")

    def test_dock_dresses_only_while_winter_is_on(self):
        text = self.dock()
        self.assertIn("WinterFrost", text)
        self.assertIn("SnowDrift", text)
        self.assertEqual(text.count("visible: Persistent.states.winter.enable"), 2)

    def test_drift_rotates_with_the_dock_position(self):
        text = self.dock()
        self.assertIn('"top" ? 180', text)
        self.assertIn('"right" ? 90', text)
        self.assertIn('"left" ? 270', text)


if __name__ == "__main__":
    unittest.main()
