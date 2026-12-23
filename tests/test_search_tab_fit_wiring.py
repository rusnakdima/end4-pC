#!/usr/bin/env python3
"""Static wiring checks for search tab sizing and selected-pill styling."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/overview/CategoryTabs.qml").read_text(encoding="utf-8")


class TabFitTests(unittest.TestCase):
    def test_tabs_carry_icons(self):
        self.assertIn("MaterialSymbol", SOURCE)
        self.assertIn("function iconFor(", SOURCE)
        for icon in ("add_reaction", "content_paste_search", "terminal", "travel_explore"):
            self.assertIn(icon, SOURCE)

    def test_labels_are_all_or_nothing(self):
        self.assertIn("readonly property bool labelsFit", SOURCE)
        self.assertIn("visible: root.labelsFit", SOURCE)
        self.assertNotIn("elide: Text.ElideRight", SOURCE)

    def test_selected_pill_is_subtle(self):
        self.assertIn("Appearance.colors.colTertiaryContainer", SOURCE)
        self.assertIn("Appearance.colors.colOnTertiaryContainer", SOURCE)
        self.assertNotIn("tab.selected ? Appearance.colors.colPrimary", SOURCE)


if __name__ == "__main__":
    unittest.main()
