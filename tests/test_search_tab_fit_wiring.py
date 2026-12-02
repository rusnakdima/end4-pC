#!/usr/bin/env python3
"""Static wiring checks for search tab sizing and selected-pill styling."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/overview/CategoryTabs.qml").read_text(encoding="utf-8")


class TabFitTests(unittest.TestCase):
    def test_tabs_have_fixed_width(self):
        self.assertIn("Layout.preferredWidth: 72", SOURCE)
        self.assertIn("Layout.fillWidth: false", SOURCE)
        self.assertIn("implicitWidth: root.tabIds().length * 72", SOURCE)

    def test_label_is_constrained(self):
        self.assertIn("width: parent.width - 12", SOURCE)
        self.assertIn("horizontalAlignment: Text.AlignHCenter", SOURCE)
        self.assertIn("elide: Text.ElideRight", SOURCE)

    def test_selected_pill_is_subtle(self):
        self.assertIn("Appearance.colors.colTertiaryContainer", SOURCE)
        self.assertIn("Appearance.colors.colOnTertiaryContainer", SOURCE)
        self.assertNotIn("tab.selected ? Appearance.colors.colPrimary", SOURCE)


if __name__ == "__main__":
    unittest.main()
