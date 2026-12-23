#!/usr/bin/env python3
"""Static wiring checks for the ii global search tab strip."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class SearchTabsWiringTests(unittest.TestCase):
    def test_strip_present(self):
        widget = source("modules/ii/overview/SearchWidget.qml")
        strip = source("modules/ii/overview/CategoryTabs.qml")
        self.assertIn("CategoryTabs", widget)
        self.assertIn("categoryTabs", widget)
        self.assertIn("LauncherSearch.setActiveCategory(", strip)  # moveSelection
        self.assertIn("LauncherSearch.activateCategory(", strip)   # click writes the prefix
        self.assertIn("LauncherSearch.activeCategory", strip)

    def test_results_bound_to_tab_results(self):
        widget = source("modules/ii/overview/SearchWidget.qml")
        self.assertIn("LauncherSearch.tabResults", widget)
        bindings = [line.strip() for line in widget.splitlines() if "resultModel.values =" in line]
        self.assertTrue(bindings)
        self.assertTrue(all("LauncherSearch.tabResults" in line for line in bindings))

    def test_tabbed_search_lifecycle(self):
        widget = source("modules/ii/overview/SearchWidget.qml")
        self.assertIn("LauncherSearch.setTabbedSearchActive(true)", widget)
        self.assertIn("LauncherSearch.resetCategory()", widget)

    def test_prefix_write_back(self):
        bar = source("modules/ii/overview/SearchBar.qml")
        self.assertIn("onPrefixConsumed", bar)
        self.assertIn("searchInput.text =", bar)

    def test_no_tab_key_handling_added(self):
        strip = source("modules/ii/overview/CategoryTabs.qml")
        self.assertNotIn("Qt.Key_Tab", strip)


if __name__ == "__main__":
    unittest.main()
