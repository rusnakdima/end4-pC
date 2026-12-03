#!/usr/bin/env python3
"""Wiring checks for the global search app context menu."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


class SearchContextMenuTests(unittest.TestCase):
    def setUp(self):
        self.item = source("modules/ii/overview/SearchItem.qml")
        self.widget = source("modules/ii/overview/SearchWidget.qml")
        self.menu = source("modules/common/widgets/DockContextMenu.qml")

    def test_result_row_opens_menu_on_right_click(self):
        self.assertIn("property var contextMenu", self.item)
        self.assertIn("property string appId: entry?.id", self.item)
        self.assertIn("altAction:", self.item)
        self.assertIn("root.contextMenu.open(root, root.appId)", self.item)

    def test_search_widget_supplies_one_menu_to_the_delegate(self):
        self.assertIn("DockContextMenu", self.widget)
        self.assertIn("contextMenu: appContextMenu", self.widget)

    def test_menu_launches_app_on_numbered_workspace(self):
        self.assertIn('Translation.tr("Open in workspace")', self.menu)
        self.assertIn('hl.dsp.exec_cmd("', self.menu)
        self.assertIn('{ workspace = "${workspaceId} silent" }', self.menu)

    def test_menu_anchor_can_be_overridden(self):
        self.assertIn("property int anchorSide: -1", self.menu)
        self.assertIn("anchorSide >= 0", self.menu)


if __name__ == "__main__":
    unittest.main()
