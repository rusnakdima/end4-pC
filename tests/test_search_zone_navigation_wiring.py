#!/usr/bin/env python3
"""Static wiring checks for global search keyboard navigation.

Tab applies the highlighted option. Left/Right move tabs, Up/Down move the
result list, and none of them moves keyboard focus. No zone borders are drawn;
the selected tab pill carries the only tertiary highlight.
"""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
WIDGET = (REPO / "modules/ii/overview/SearchWidget.qml").read_text(encoding="utf-8")
TABS = (REPO / "modules/ii/overview/CategoryTabs.qml").read_text(encoding="utf-8")
BAR = (REPO / "modules/ii/overview/SearchBar.qml").read_text(encoding="utf-8")


def function_body(text, name):
    match = re.search(rf"function {name}\([^)]*\) \[?\{{(?P<body>.*?)\n\s*\}}", text, re.S)
    return match.group("body") if match else ""


class SearchNavigationTests(unittest.TestCase):
    def test_tab_applies_highlighted_result_without_cycling_focus(self):
        body = function_body(WIDGET, "handleTab")
        self.assertIn("root.acceptHighlightedResult()", body)
        for old in ("focusTabs()", "focusField()", "focusResults()", "activeZone",
                    "if (control)", "else if"):
            self.assertNotIn(old, body)

    def test_left_right_change_tabs(self):
        self.assertIn("Qt.Key_Left", WIDGET)
        self.assertIn("Qt.Key_Right", WIDGET)
        self.assertIn("categoryTabs.moveSelection(", WIDGET)
        self.assertNotIn('activeZone === "tabs"', WIDGET)

    def test_up_down_change_result_list_without_moving_focus(self):
        self.assertIn("Qt.Key_Up", WIDGET)
        self.assertIn("Qt.Key_Down", WIDGET)
        self.assertIn("appResults.incrementCurrentIndex()", WIDGET)
        self.assertIn("appResults.decrementCurrentIndex()", WIDGET)
        self.assertNotIn('activeZone === "results"', WIDGET)

    def test_arrow_handlers_do_not_steal_focus(self):
        # Focus stays in the input so typing continues after navigating.
        handler = re.search(
            r"if \(event\.key === Qt\.Key_Left.*?\n\s*return;\n\s*\}",
            WIDGET,
            re.S,
        )
        self.assertIsNotNone(handler)
        for old in ("forceActiveFocus", "focusField", "focusResults"):
            self.assertNotIn(old, handler.group(0))

    def test_no_zone_borders(self):
        self.assertEqual(WIDGET.count("border.color: ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)"), 0)
        self.assertEqual(WIDGET.count("border.width: 1"), 0)

    def test_selected_tab_keeps_tertiary_highlight(self):
        self.assertIn("Appearance.colors.colTertiaryContainer", TABS)
        self.assertIn("Appearance.colors.colOnTertiaryContainer", TABS)

    def test_field_forwards_tab(self):
        self.assertIn("signal tabKey(bool shift, bool control)", BAR)
        self.assertIn("Qt.Key_Tab", BAR)
        self.assertIn("Qt.Key_Backtab", BAR)
        self.assertIn("onTabKey", WIDGET)

    def test_field_forwards_arrows_while_it_has_focus(self):
        # The TextField consumes arrow keys itself. Up/Down always navigate
        # results; Left/Right only with Alt, so plain arrows keep moving the
        # caret.
        self.assertIn("signal arrowKey(int key)", BAR)
        self.assertIn("onArrowKey", WIDGET)
        self.assertIsNotNone(re.search(
            r"event\.key === Qt\.Key_Up \|\| event\.key === Qt\.Key_Down", BAR))
        self.assertIsNotNone(re.search(
            r"\(event\.key === Qt\.Key_Left \|\| event\.key === Qt\.Key_Right\)\s*"
            r"&& \(event\.modifiers & Qt\.AltModifier\)", BAR))

    def test_wrappers_keep_search_width(self):
        self.assertIn("implicitWidth: Math.max(searchBar.implicitWidth, categoryTabs.implicitWidth)", WIDGET)
        self.assertIn("implicitWidth: categoryTabs.implicitWidth", WIDGET)
        self.assertIn("implicitWidth: appResults.implicitWidth", WIDGET)

    def test_no_completion_strip_between_tabs_and_results(self):
        self.assertNotIn("CompletionStrip", WIDGET)


if __name__ == "__main__":
    unittest.main()
