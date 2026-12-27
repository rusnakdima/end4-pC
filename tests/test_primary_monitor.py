#!/usr/bin/env python3
"""Offline tests for the Displays primary-monitor state and ordering."""

import contextlib
import importlib.machinery
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[1]
SCRIPTS = REPO / "scripts" / "hyprland"


def load_module(name, filename):
    loader = importlib.machinery.SourceFileLoader(name, str(SCRIPTS / filename))
    spec = importlib.util.spec_from_loader(name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


sys.path.insert(0, str(SCRIPTS))
display_state = load_module("display_state_test", "display_state.py")
monitor_configurator = load_module("monitor_configurator_test", "monitor_configurator.py")


class PrimaryMonitorStateTest(unittest.TestCase):
    def test_state_roundtrip_is_atomic_json(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "end4-pC" / "displays.json"
            data = display_state.write_state("DP-2", path)
            self.assertEqual(data, {"primary": "DP-2"})
            self.assertEqual(json.loads(path.read_text()), {"primary": "DP-2"})
            self.assertEqual(display_state.read_state(path), {"primary": "DP-2"})
            display_state.write_state("", path)
            self.assertEqual(display_state.read_state(path), {"primary": ""})

    def test_invalid_monitor_name_is_rejected_and_reads_as_empty(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "displays.json"
            with self.assertRaises(ValueError):
                display_state.write_state('eDP-1"; os.execute("x")', path)
            path.write_text('{"primary": "bad name"}')
            self.assertEqual(display_state.read_state(path), {"primary": ""})

    def test_reorder_moves_selected_block_and_comment_first(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "monitors.lua"
            path.write_text(
                "-- Machine specific monitor layout.\n\n"
                "-- Internal laptop panel\n"
                "hl.monitor({\n"
                '    output = "eDP-1",\n'
                '    mode = "1920x1200@165.01",\n'
                "})\n\n"
                "-- External display\n"
                "hl.monitor({\n"
                '    output = "DP-2",\n'
                '    position = "1920x0",\n'
                "})\n\n"
                "-- Fallback\n"
                "hl.monitor({\n"
                '    output = "",\n'
                "    position = \"auto\",\n"
                "})\n"
            )
            self.assertTrue(monitor_configurator.reorder_block_first(str(path), "DP-2"))
            text = path.read_text()
            self.assertLess(text.index('output = "DP-2"'), text.index('output = "eDP-1"'))
            self.assertLess(text.index('output = "DP-2"'), text.index('output = ""'))
            # The comment attached to DP-2 moves with it, not with the old first block.
            self.assertLess(text.index("-- External display"), text.index('output = "DP-2"'))
            self.assertLess(text.index('output = "DP-2"'), text.index("-- Internal laptop panel"))
            # Already primary is a no-op.
            self.assertFalse(monitor_configurator.reorder_block_first(str(path), "DP-2"))

    def test_cli_set_primary_saves_state_and_reorders_monitors(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "displays.json"
            lua = Path(tmp) / "monitors.lua"
            lua.write_text(
                'hl.monitor({\n    output = "eDP-1",\n})\n\n'
                'hl.monitor({\n    output = "HDMI-A-1",\n})\n'
            )
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                rc = display_state.main([
                    "--set-primary", "HDMI-A-1",
                    "--file", str(lua),
                    "--state-file", str(state),
                ])
            self.assertEqual(rc, 0)
            payload = json.loads(out.getvalue())
            self.assertEqual(payload["primary"], "HDMI-A-1")
            self.assertTrue(payload["reordered"])
            self.assertLess(lua.read_text().index("HDMI-A-1"), lua.read_text().index("eDP-1"))
            self.assertEqual(json.loads(state.read_text()), {"primary": "HDMI-A-1"})

    def test_cli_get_prints_saved_primary(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "displays.json"
            state.write_text('{"primary": "eDP-1"}\n')
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                rc = display_state.main(["--get", "--state-file", str(state)])
            self.assertEqual(rc, 0)
            self.assertEqual(json.loads(out.getvalue()), {"primary": "eDP-1"})

    def test_settings_pages_expose_primary_monitor_controls(self):
        hypr_displays = (REPO / "modules/ii/settings/pages/HyprlandDisplays.qml").read_text()
        niri_displays = (REPO / "modules/ii/settings/pages/NiriDisplays.qml").read_text()
        for text in (hypr_displays, niri_displays):
            self.assertIn('Translation.tr("Primary monitor")', text)
            self.assertIn("monitorConfig.setPrimary", text)
            self.assertIn("monitorConfig.clearPrimary", text)
            self.assertIn("monitorConfig.isPrimary", text)
        hypr_model = (REPO / "modules/common/models/hyprland/MonitorConfigOption.qml").read_text()
        self.assertIn("display_state.py", hypr_model)
        self.assertIn('--set-primary', hypr_model)
        self.assertIn("default_monitor", hypr_model)
        niri_model = (REPO / "modules/common/models/niri/MonitorConfigOption.qml").read_text()
        self.assertIn("display_state.py", niri_model)
        niri_config = (REPO / "services/NiriConfig.qml").read_text()
        self.assertIn("focus-at-startup", niri_config)
        monitor_rect = (REPO / "modules/common/widgets/MonitorRect.qml").read_text()
        self.assertIn("isPrimary", monitor_rect)


if __name__ == "__main__":
    unittest.main()
