#!/usr/bin/env python3
"""Static wiring checks for the launcher tab-completion UIs."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class IiOverviewWiringTests(unittest.TestCase):
    def test_ii_tab_applies_highlighted_result(self):
        text = source("modules/ii/overview/SearchWidget.qml")
        self.assertIn("Qt.Key_Tab", text)
        self.assertIn("LauncherSearch.acceptResultOption(", text)
        self.assertNotIn("LauncherSearch.acceptCompletion()", text)
        self.assertNotIn("results[0].name", text)

    def test_ii_searchbar_forwards_tab_and_defers_enter(self):
        text = source("modules/ii/overview/SearchBar.qml")
        self.assertIn("signal tabKey(bool shift, bool control)", text)
        self.assertIn("Keys.onPressed", text)
        self.assertNotIn("itemAtIndex(0)", text)

    def test_ii_selection_follows_current_index(self):
        text = source("modules/ii/overview/SearchItem.qml")
        self.assertIn("selected: ListView.isCurrentItem", text)
        self.assertNotIn("root.hovered || root.focus", text)

    def test_ii_down_advances_from_selected_first_row(self):
        text = source("modules/ii/overview/SearchWidget.qml")
        self.assertIn("function focusNextItem()", text)
        self.assertIn("appResults.incrementCurrentIndex()", text)
        self.assertIn("root.focusNextItem()", text)

    def test_ii_strip_absent(self):
        # The global search shows tabs followed directly by results; the
        # completion strip is no longer part of this surface.
        widget = source("modules/ii/overview/SearchWidget.qml")
        self.assertNotIn("CompletionStrip", widget)


class CommandExecutionTests(unittest.TestCase):
    def test_command_results_run_in_terminal(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("${Config.options.apps.terminal} fish -C", text)
        self.assertIn("StringUtils.shellSingleQuoteEscape(cleanedCommand)", text)
        self.assertNotIn('["bash", "-c", root.resultQuery.startsWith', text)

    def test_completed_command_is_first_result(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("startsWithShellCommandPrefix || root.completionActive", text)


class WaffleStartMenuWiringTests(unittest.TestCase):
    def test_waffle_tab_applies_highlighted_result(self):
        text = source("modules/waffle/startMenu/StartMenuContent.qml")
        self.assertIn("Qt.Key_Tab", text)
        self.assertIn("LauncherSearch.acceptResultOption(", text)
        self.assertNotIn("LauncherSearch.acceptCompletion()", text)

    def test_waffle_results_expose_current_entry(self):
        text = source("modules/waffle/startMenu/searchPage/SearchResults.qml")
        self.assertIn("function currentEntry()", text)

    def test_waffle_strip_present(self):
        bar = source("modules/waffle/startMenu/SearchBar.qml")
        strip = source("modules/waffle/startMenu/CompletionStrip.qml")
        self.assertIn("CompletionStrip", bar)
        self.assertIn("LauncherSearch.acceptCompletion(", strip)


if __name__ == "__main__":
    unittest.main()
