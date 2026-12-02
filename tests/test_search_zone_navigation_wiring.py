#!/usr/bin/env python3
"""Static wiring checks for global search focus zones."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
WIDGET = (REPO / "modules/ii/overview/SearchWidget.qml").read_text(encoding="utf-8")
TABS = (REPO / "modules/ii/overview/CategoryTabs.qml").read_text(encoding="utf-8")


class ZoneNavigationTests(unittest.TestCase):
    def test_tab_cycle(self):
        for needle in ("Qt.Key_Tab", "Qt.ShiftModifier", "focusField()", "focusTabs()", "focusResults()"):
            self.assertIn(needle, WIDGET)

    def test_arrows_are_zone_local(self):
        self.assertIn('activeZone === "tabs"', WIDGET)
        self.assertIn('activeZone === "results"', WIDGET)
        self.assertIn("moveSelection(delta)", TABS)

    def test_zone_borders(self):
        self.assertEqual(WIDGET.count("border.color: ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)"), 3)

    def test_completion_moved_to_ctrl_tab(self):
        self.assertIn("Qt.ControlModifier", WIDGET)
        self.assertIn("acceptHighlightedResult()", WIDGET)

    def test_no_input_list_arrow_jump(self):
        self.assertNotIn("Qt.Key_Down && searchBar.searchInput.activeFocus", WIDGET)
        self.assertNotIn("KeyNavigation.up: searchBar", WIDGET)

    def test_zone_syncs_with_actual_focus(self):
        self.assertEqual(WIDGET.count("onActiveFocusChanged"), 3)
        self.assertIn('root.activeZone = "field"', WIDGET)
        self.assertIn('root.focusResults()', WIDGET)

    def test_no_completion_strip_between_tabs_and_results(self):
        self.assertNotIn("CompletionStrip", WIDGET)

    def test_field_forwards_tab(self):
        bar = (REPO / "modules/ii/overview/SearchBar.qml").read_text(encoding="utf-8")
        self.assertIn("signal tabKey(bool shift, bool control)", bar)
        self.assertIn("Qt.Key_Tab", bar)
        self.assertIn("Qt.Key_Backtab", bar)
        self.assertIn("Qt.Key_Backtab", WIDGET)
        self.assertIn("onTabKey", WIDGET)

    def test_wrappers_keep_search_width(self):
        self.assertIn("implicitWidth: Math.max(searchBar.implicitWidth, categoryTabs.implicitWidth)", WIDGET)
        self.assertIn("implicitWidth: categoryTabs.implicitWidth", WIDGET)
        self.assertIn("implicitWidth: appResults.implicitWidth", WIDGET)

    def test_border_is_subtle(self):
        self.assertEqual(WIDGET.count("border.width: 1"), 3)
        self.assertIn("ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)", WIDGET)

    def test_borders_are_not_layout_children(self):
        self.assertNotIn("anchors.fill: searchBar", WIDGET)
        self.assertNotIn("anchors.fill: categoryTabs", WIDGET)
        self.assertNotIn("anchors.fill: appResults", WIDGET)


if __name__ == "__main__":
    unittest.main()
