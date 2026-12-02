#!/usr/bin/env python3
"""Regression wiring checks for math in All and the search field geometry."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
ENGINE = (REPO / "services/LauncherSearch.qml").read_text(encoding="utf-8")
HELPER = (REPO / "modules/common/functions/LauncherTabs.js").read_text(encoding="utf-8")
WIDGET = (REPO / "modules/ii/overview/SearchWidget.qml").read_text(encoding="utf-8")


class SearchLayoutAndMathTests(unittest.TestCase):
    def test_math_is_its_own_category(self):
        self.assertIn('mathFactory.category = "math"', ENGINE)
        self.assertIn("math: 1", ENGINE)
        self.assertIn('"math"', HELPER)

    def test_field_uses_full_block_width(self):
        self.assertIn("implicitWidth: Math.max(searchBar.implicitWidth, categoryTabs.implicitWidth)", WIDGET)
        self.assertNotIn("anchors.margins: verticalPadding", WIDGET)

    def test_input_fills_the_row(self):
        bar = (REPO / "modules/ii/overview/SearchBar.qml").read_text(encoding="utf-8")
        field = bar.split("ToolbarTextField {", 1)[1].split("IconToolbarButton {", 1)[0]
        self.assertIn("Layout.fillWidth: true", field)

    def test_field_keeps_its_height(self):
        self.assertIn("implicitHeight: searchBar.implicitHeight + 8", WIDGET)


if __name__ == "__main__":
    unittest.main()
