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

    @staticmethod
    def kitty_client(workspace="2", monitor=0, floating=False, fullscreen=1):
        return {
            "class": "kitty",
            "workspace": {"name": workspace},
            "monitor": monitor,
            "floating": floating,
            "fullscreen": fullscreen,
            "at": [10, 20],
            "size": [800, 600],
        }

    def test_terminal_windows_strips_fullscreen_and_resolves_monitor(self):
        clients = json.dumps([
            self.kitty_client(workspace="2", fullscreen=1),
            {"class": "zen", "workspace": {"name": "11"}, "monitor": 1},
            self.kitty_client(workspace="special:minimized", monitor=0),
        ])
        monitors = json.dumps([{"id": 0, "name": "eDP-1"}, {"id": 1, "name": "DP-2"}])
        windows = layout.terminal_windows(clients, monitors)
        # Only real kitty windows: no zen, no special-workspace terminals.
        self.assertEqual(len(windows), 1)
        self.assertEqual(windows[0]["app_id"], "kitty")
        self.assertEqual(windows[0]["launch_cmd"], "kitty")
        self.assertEqual(windows[0]["workspace"], "2")
        self.assertEqual(windows[0]["monitor"], "eDP-1")
        # A maximized terminal must come back tiled, never over every app.
        self.assertIs(windows[0]["fullscreen"], False)

    def test_inject_terminal_windows_appends_once_per_open_kitty(self):
        path = self.session_file(
            '[[window]]\napp_id = "zen"\nlaunch_cmd = "/opt/zen/zen"\n'
            'workspace = "11"\nmonitor = "DP-2"\n'
        )
        clients = json.dumps([self.kitty_client(), self.kitty_client(workspace="5")])
        monitors = json.dumps([{"id": 0, "name": "eDP-1"}])
        self.assertEqual(layout.inject_terminal_windows(path, clients, monitors), 2)
        text = path.read_text()
        self.assertEqual(text.count('app_id = "kitty"'), 2)
        self.assertIn("fullscreen = false", text)
        self.assertNotIn("fullscreen = true", text)
        # Re-injecting the same clients (daemon did not resave) is a no-op.
        self.assertEqual(layout.inject_terminal_windows(path, clients, monitors), 0)
        self.assertEqual(path.read_text(), text)
        windows = layout.read_windows(path)
        self.assertEqual(len(windows), 3)

    def test_write_terminal_snapshot_rewrites_from_current_clients(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = Path(tmp.name) / "end4pc-terminal.toml"
        clients = json.dumps([self.kitty_client(workspace="3")])
        monitors = json.dumps([{"id": 0, "name": "eDP-1"}])
        self.assertEqual(layout.write_terminal_snapshot(path, clients, monitors), 1)
        self.assertEqual(len(layout.read_windows(path)), 1)
        # Terminal closed since: the snapshot must not resurrect it.
        self.assertEqual(layout.write_terminal_snapshot(path, "[]", monitors), 0)
        self.assertEqual(layout.read_windows(path), [])

    def test_missing_windows_skips_blank_launch_cmd(self):
        windows = [
            {"app_id": "portal", "launch_cmd": "", "workspace": "2", "monitor": "eDP-1"},
        ]
        clients = json.dumps([])
        self.assertEqual(layout.missing_windows(windows, clients, []), [])

    def test_merge_windows_collapses_the_shared_terminal_entry(self):
        base = [
            {"app_id": "kitty", "launch_cmd": "kitty", "workspace": "2", "monitor": "eDP-1"},
            {"app_id": "zen", "launch_cmd": "/opt/zen/zen", "workspace": "11", "monitor": "DP-2"},
        ]
        extra = [
            {"app_id": "kitty", "launch_cmd": "kitty", "workspace": "2", "monitor": "eDP-1"},
        ]
        merged = layout.merge_windows(base, extra)
        self.assertEqual([w["app_id"] for w in merged], ["kitty", "zen"])
        # The terminal is live: after merging, nothing is missing. Concatenating
        # the lists would have relaunched a second kitty.
        clients = json.dumps([{"class": "kitty", "workspace": {"name": "2"}}])
        missing = layout.missing_windows(merged, clients, [])
        self.assertNotIn("kitty", [w["app_id"] for w in missing])

    def test_merge_windows_keeps_a_sidecar_only_terminal(self):
        base = [
            {"app_id": "zen", "launch_cmd": "/opt/zen/zen", "workspace": "11", "monitor": "DP-2"},
        ]
        extra = [
            {"app_id": "kitty", "launch_cmd": "kitty", "workspace": "5", "monitor": "eDP-1"},
        ]
        merged = layout.merge_windows(base, extra)
        self.assertEqual([w["app_id"] for w in merged], ["zen", "kitty"])

    def fake_proc(self, *cmdlines):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        for index, argv in enumerate(cmdlines):
            entry = root / str(100 + index)
            entry.mkdir()
            (entry / "cmdline").write_bytes(b"\0".join(a.encode() for a in argv) + b"\0")
        return root

    def test_running_executables_reads_argv0_and_absolute_paths(self):
        proc = self.fake_proc(
            ["/opt/zen-browser-bin/zen-bin", "--new-window"],
            ["java", "/opt/rustrover/bin/rustrover"],
        )
        running = layout.running_executables(proc)
        self.assertIn("zen-bin", running)
        self.assertIn("rustrover", running)

    def test_missing_windows_treats_a_running_app_as_pending(self):
        windows = [
            {"app_id": "zen", "launch_cmd": "/opt/zen-browser-bin/zen-bin",
             "workspace": "11", "monitor": "DP-2"},
            {"app_id": "foo", "launch_cmd": "foo-launcher", "workspace": "3", "monitor": "eDP-1"},
        ]
        proc = self.fake_proc(["/opt/zen-browser-bin/zen-bin"])
        running = layout.running_executables(proc)
        missing = layout.missing_windows(windows, "[]", [], running)
        self.assertEqual([w["app_id"] for w in missing], ["foo"])

    def test_command_running_matches_a_wrapper_binary_by_prefix(self):
        running = {"t3code", "bash"}
        self.assertTrue(layout.command_running("t3code-nightly", running))
        # A shell wrapper says nothing about the app it starts.
        self.assertFalse(layout.command_running("sh -c 'cd /x && exec kitty'", running))

    def test_command_running_ignores_a_too_short_prefix(self):
        running = {"zen-bin"}
        self.assertFalse(layout.command_running("zen", running))

    @staticmethod
    def zen_client(workspace="6", monitor=0, fullscreen=1):
        return {
            "class": "zen",
            "workspace": {"name": workspace},
            "monitor": monitor,
            "floating": False,
            "fullscreen": fullscreen,
            "at": [10, 20],
            "size": [800, 600],
        }

    def test_excluded_windows_records_kitty_and_zen(self):
        # kitty and zen are both excluded from the hypr-persist daemon:
        # kitty because the daemon reapplies its fullscreen flag, zen
        # because launching it once per saved window duplicated every
        # window. The custom layer records both placements itself.
        clients = json.dumps([
            self.kitty_client(workspace="1"),
            self.zen_client(workspace="6"),
            self.zen_client(workspace="special:minimized"),
            {"class": "codium", "workspace": {"name": "12"}, "monitor": 0},
        ])
        monitors = json.dumps([{"id": 0, "name": "eDP-1"}])
        windows = layout.excluded_windows(clients, monitors)
        self.assertEqual([w["app_id"] for w in windows], ["kitty", "zen"])
        self.assertEqual(windows[1]["workspace"], "6")
        self.assertEqual(windows[1]["launch_cmd"], "/opt/zen-browser-bin/zen-bin")
        # A maximized browser must not come back maximized over every app.
        self.assertIs(windows[1]["fullscreen"], False)

    def test_terminal_snapshot_includes_zen_placement(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = Path(tmp.name) / "end4pc-terminal.toml"
        clients = json.dumps([self.kitty_client(), self.zen_client()])
        monitors = json.dumps([{"id": 0, "name": "eDP-1"}])
        self.assertEqual(layout.write_terminal_snapshot(path, clients, monitors), 2)
        self.assertEqual([w["app_id"] for w in layout.read_windows(path)],
                         ["kitty", "zen"])

    def test_inject_terminal_windows_records_zen_once(self):
        # The daemon restore at next login launches one process per entry
        # in last.toml, and zen is single-instance: injecting two zen
        # windows would relaunch it twice (the duplicate-window bug).
        # The sidecar snapshot keeps every zen placement for silent
        # moves; the injected session gets exactly one zen entry.
        path = self.session_file(
            '[[window]]\napp_id = "codium"\nlaunch_cmd = "/usr/bin/codium"\n'
            'workspace = "12"\nmonitor = "eDP-1"\n'
        )
        clients = json.dumps([self.zen_client(workspace="6"),
                              self.zen_client(workspace="11")])
        monitors = json.dumps([{"id": 0, "name": "eDP-1"}])
        self.assertEqual(layout.inject_terminal_windows(path, clients, monitors), 1)
        self.assertEqual(layout.inject_terminal_windows(path, clients, monitors), 0)
        windows = layout.read_windows(path)
        self.assertEqual([w["app_id"] for w in windows], ["codium", "zen"])
        self.assertEqual(windows[1]["workspace"], "6")

    def test_misplaced_windows_moves_a_window_on_the_wrong_workspace(self):
        windows = [
            {"app_id": "zen", "launch_cmd": "/opt/zen-browser-bin/zen-bin",
             "workspace": "6", "monitor": "eDP-1"},
        ]
        clients = json.dumps([
            {"class": "zen", "address": "0xabc", "workspace": {"name": "1"}},
        ])
        moves = layout.misplaced_windows(windows, clients)
        self.assertEqual(moves, [{"app_id": "zen", "address": "0xabc", "workspace": "6"}])

    def test_misplaced_windows_leaves_correct_and_stashed_windows_alone(self):
        windows = [
            {"app_id": "zen", "launch_cmd": "/opt/zen-browser-bin/zen-bin",
             "workspace": "6", "monitor": "eDP-1"},
        ]
        correct = json.dumps([
            {"class": "zen", "address": "0xabc", "workspace": {"name": "6"}},
        ])
        self.assertEqual(layout.misplaced_windows(windows, correct), [])
        stashed = json.dumps([
            {"class": "zen", "address": "0xabc",
             "workspace": {"name": "special:minimized"}},
        ])
        self.assertEqual(layout.misplaced_windows(windows, stashed), [])


if __name__ == "__main__":
    unittest.main()
