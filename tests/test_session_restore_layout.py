#!/usr/bin/env python3
"""Offline tests for session layout rules and missing-window reconciliation."""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
MODULE = REPO / "scripts/hypr-session-restore/layout.py"

SPEC = importlib.util.spec_from_file_location("end4pc_session_layout", MODULE)
layout = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(layout)


class SessionLayoutTests(unittest.TestCase):
    def session_file(self, text):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = Path(tmp.name) / "last.toml"
        path.write_text(text)
        return path

    def test_read_windows_parses_all_fields(self):
        path = self.session_file(
            '[[window]]\n'
            'app_id = "zen"\n'
            'launch_cmd = "env BAMF_DESKTOP_FILE_HINT=/x /usr/bin/zen-bin --new-window"\n'
            'workspace = "11"\n'
            'monitor = "DP-2"\n'
            '\n'
            '[[window]]\n'
            'app_id = "kitty"\n'
            'launch_cmd = "kitty"\n'
            'workspace = "1"\n'
            'monitor = "eDP-1"\n'
        )
        windows = layout.read_windows(path)
        self.assertEqual(len(windows), 2)
        self.assertEqual(windows[0], {
            "app_id": "zen",
            "launch_cmd": "env BAMF_DESKTOP_FILE_HINT=/x /usr/bin/zen-bin --new-window",
            "workspace": "11",
            "monitor": "DP-2",
        })
        self.assertEqual(windows[1]["workspace"], "1")

    def test_build_rules_binds_only_connected_monitors(self):
        windows = [
            {"app_id": "a", "launch_cmd": "a", "workspace": "3", "monitor": "eDP-1"},
            {"app_id": "b", "launch_cmd": "b", "workspace": "11", "monitor": "DP-2"},
        ]
        block = layout.build_rules(windows, ["eDP-1"])
        self.assertIn('hl.workspace_rule({ workspace = "3", monitor = "eDP-1" })', block)
        self.assertNotIn("DP-2", block)

    def test_build_rules_deduplicates_workspace_monitor_pairs(self):
        windows = [
            {"app_id": "a", "launch_cmd": "a", "workspace": "1", "monitor": "eDP-1"},
            {"app_id": "b", "launch_cmd": "b", "workspace": "1", "monitor": "eDP-1"},
        ]
        block = layout.build_rules(windows, ["eDP-1"])
        self.assertEqual(block.count("hl.workspace_rule("), 1)

    def test_render_file_preserves_user_text_and_is_idempotent(self):
        old_block = layout.build_rules(
            [{"app_id": "a", "launch_cmd": "a", "workspace": "1", "monitor": "eDP-1"}],
            ["eDP-1"],
        )
        existing = "-- my own tuning\n" + old_block + "-- another user line\n"
        new_block = layout.build_rules(
            [{"app_id": "b", "launch_cmd": "b", "workspace": "3", "monitor": "DP-2"}],
            ["DP-2"],
        )
        rendered = layout.render_file(existing, new_block)
        self.assertIn("-- my own tuning", rendered)
        self.assertIn("-- another user line", rendered)
        self.assertIn('workspace = "3"', rendered)
        self.assertNotIn('workspace = "1"', rendered)
        self.assertEqual(layout.render_file(rendered, new_block), rendered)

    def test_build_rules_escapes_quoted_workspace_names(self):
        workspace = 'name:"quoted"'
        monitor = 'DP-2'
        block = layout.build_rules(
            [{"app_id": "a", "launch_cmd": "a",
              "workspace": workspace, "monitor": monitor}],
            [monitor],
        )
        expected = 'hl.workspace_rule({ workspace = %s, monitor = %s })' % (
            json.dumps(workspace), json.dumps(monitor))
        self.assertIn(expected, block)

    def test_missing_windows_handles_duplicate_classes(self):
        windows = [
            {"app_id": "zen", "launch_cmd": "/opt/zen/zen", "workspace": "11", "monitor": "DP-2"},
            {"app_id": "zen", "launch_cmd": "/opt/zen/zen", "workspace": "19", "monitor": "DP-2"},
        ]
        clients = json.dumps([
            {"class": "zen", "workspace": {"name": "11"}},
        ])
        missing = layout.missing_windows(windows, clients, ["zen:11"])
        self.assertEqual([w["workspace"] for w in missing], ["19"])

    def test_missing_windows_skips_blank_launch_cmd(self):
        windows = [
            {"app_id": "portal", "launch_cmd": "", "workspace": "2", "monitor": "eDP-1"},
        ]
        clients = json.dumps([])
        self.assertEqual(layout.missing_windows(windows, clients, []), [])


if __name__ == "__main__":
    unittest.main()
