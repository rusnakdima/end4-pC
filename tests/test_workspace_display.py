#!/usr/bin/env python3
"""Regression tests for workspace indicators and Hyprland event storms."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(rel):
    return (REPO / rel).read_text(encoding="utf-8")


class WorkspaceDisplayTests(unittest.TestCase):
    def test_workspace_occupancy_uses_live_toplevels(self):
        text = source("modules/common/models/WorkspaceModel.qml")
        self.assertIn("ws.toplevels?.values?.length > 0", text)
        self.assertNotIn("ws.windows > 0", text)
        self.assertNotIn("ws.id !== root.activeNumber", text)

    def test_focus_is_resolved_per_monitor(self):
        text = source("services/HyprlandBackend.qml")
        self.assertNotIn("w.address === HyprlandData.activeWorkspace?.lastwindow", text)
        self.assertIn("activeWorkspace?.lastwindow === w.address", text)
        self.assertIn("Hyprland.monitors?.values", text)

    def test_raw_event_debounce_is_at_least_250ms(self):
        text = source("services/HyprlandData.qml")
        self.assertIn("interval: 250", text)

    def test_unknown_events_do_not_trigger_a_full_refresh(self):
        text = source("services/HyprlandData.qml")
        self.assertIn('"layerdirty"', text)
        self.assertIn('"activelayout"', text)
        self.assertNotIn("        } else {\n            root.queueUpdate(true, true, false, false);", text)

    def test_unchanged_client_lists_are_not_replaced(self):
        text = source("services/HyprlandData.qml")
        self.assertIn("JSON.stringify(root.windowList) !== JSON.stringify(nextClients)", text)


if __name__ == "__main__":
    unittest.main()
