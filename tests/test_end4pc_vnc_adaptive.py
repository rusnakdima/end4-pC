#!/usr/bin/env python3
"""Offline tests for adaptive VNC capture resolution."""

import importlib.machinery
import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "optional/vnc/bin/end4pc-vnc"


class End4pcVncAdaptiveTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        env = {
            "HOME": self.tmp.name,
            "XDG_CONFIG_HOME": str(Path(self.tmp.name) / "config"),
            "XDG_RUNTIME_DIR": str(Path(self.tmp.name) / "runtime"),
            "USER": "dmitriy",
        }
        with patch.dict(os.environ, env):
            loader = importlib.machinery.SourceFileLoader("end4pc_vnc_adaptive", str(SCRIPT))
            spec = importlib.util.spec_from_loader(loader.name, loader)
            self.mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(self.mod)

    def monitor(self, name="DP-2", width=1920, height=1080, modes=None):
        return {
            "name": name,
            "description": "Test output",
            "width": width,
            "height": height,
            "refreshRate": 60.0,
            "x": 1920,
            "y": 0,
            "scale": 1.0,
            "transform": 0,
            "disabled": False,
            "mirrorOf": "none",
            "availableModes": modes or [
                "1920x1080@60.00Hz",
                "1280x720@60.00Hz",
                "800x600@60.00Hz",
            ],
            "currentFormat": "XRGB2101010",
            "colorManagementPreset": "srgb",
            "sdrBrightness": 1.0,
            "sdrSaturation": 1.0,
            "vrr": False,
        }

    def adaptive_config(self, output="DP-2"):
        return {
            "capture": {"mode": "adaptive", "output": output},
            "encoding": {"disableResizing": True, "maxFps": 30},
            "behavior": {"logLevel": "warning"},
        }

    def test_fit_resolution_keeps_aspect_and_respects_native_bounds(self):
        mod = self.mod
        m = self.monitor("eDP-1", 1920, 1200,
                         ["1920x1200@165.01Hz", "1280x800@60.00Hz"])
        self.assertEqual(mod.fit_adaptive_resolution(800, 600, m), (800, 600))
        # Phone portrait request is scaled down proportionally to fit.
        self.assertEqual(mod.fit_adaptive_resolution(1080, 2400, m), (540, 1200))
        self.assertEqual(mod.fit_adaptive_resolution(4000, 2000, m), (1920, 960))
        # Odd sizes are rounded to even mode dimensions; tiny sizes clamp.
        self.assertEqual(mod.fit_adaptive_resolution(801, 601, m), (800, 600))
        self.assertEqual(mod.fit_adaptive_resolution(10, 10, m), (64, 64))
        self.assertIsNone(mod.fit_adaptive_resolution(0, 600, m))
        self.assertIsNone(mod.fit_adaptive_resolution("x", 600, m))

    def test_parse_resize_lines(self):
        mod = self.mod
        line = ("DEBUG: ../wayvnc/src/main.c: 813: Client resolution changed: "
                "951x1143, capturing output DP-2 which is headless: no")
        self.assertEqual(mod.parse_adaptive_resize_line(line), (951, 1143))
        req = "DEBUG: ../neatvnc/src/server.c: 2032: Client requested resize to 800x600, result: 1"
        self.assertEqual(mod.parse_adaptive_resize_line(req), (800, 600))
        self.assertIsNone(mod.parse_adaptive_resize_line("DEBUG: unrelated"))
        self.assertIsNone(mod.parse_adaptive_resize_line("Client requested resize to 0x0"))

    def test_snapshot_and_rule_preserve_original_monitor_properties(self):
        mod = self.mod
        snapshot = mod.monitor_snapshot(self.monitor())
        self.assertEqual(snapshot["mode"], "1920x1080@60")
        self.assertEqual(snapshot["position"], "1920x0")
        self.assertEqual(snapshot["bitdepth"], 10)
        self.assertEqual(snapshot["mirror"], "")
        rule = mod.monitor_rule_lua("DP-2", snapshot, mode="800x600@60", scale=1)
        self.assertIn('output = "DP-2"', rule)
        self.assertIn('mode = "800x600@60"', rule)
        self.assertIn('position = "1920x0"', rule)
        self.assertIn("scale = 1", rule)
        self.assertIn("bitdepth = 10", rule)
        self.assertIn('cm = "srgb"', rule)
        self.assertIn('mirror = ""', rule)

    def test_resize_applies_mode_and_restore_puts_it_back(self):
        mod = self.mod
        mon = self.monitor()
        calls = []

        def fake_monitors(all_monitors=False):
            return [mon, {"name": "eDP-1", "disabled": False}]

        def fake_eval(code):
            calls.append(code)
            return 0, "ok", ""

        with patch.object(mod, "monitors", side_effect=fake_monitors), \
             patch.object(mod, "hypr_eval", side_effect=fake_eval):
            self.assertTrue(mod.adaptive_resize_request(self.adaptive_config(), 800, 600))
            self.assertEqual(len(calls), 1)
            self.assertIn('mode = "800x600@60"', calls[0])
            self.assertIn('output = "DP-2"', calls[0])
            state = mod.adaptive_summary()
            self.assertTrue(state["active"])
            self.assertEqual(state["target"], "DP-2")
            self.assertEqual((state["width"], state["height"]), (800, 600))
            self.assertEqual(state["requested"], [800, 600])
            mod.adaptive_restore()
            self.assertEqual(len(calls), 2)
            self.assertIn('mode = "1920x1080@60"', calls[1])
            self.assertIn("bitdepth = 10", calls[1])
            self.assertFalse(mod.adaptive_summary()["active"])
            self.assertFalse(mod.ADAPTIVE_STATE_FILE.exists())

    def test_resize_ignores_other_modes_and_unchanged_requests(self):
        mod = self.mod
        calls = []
        with patch.object(mod, "monitors", return_value=[self.monitor()]), \
             patch.object(mod, "hypr_eval", side_effect=lambda c: calls.append(c) or (0, "", "")):
            cfg = self.adaptive_config()
            cfg["capture"]["mode"] = "all"
            self.assertFalse(mod.adaptive_resize_request(cfg, 800, 600))
            self.assertEqual(calls, [])
            # Current mode already matches request: no monitor mode write.
            self.assertFalse(mod.adaptive_resize_request(self.adaptive_config(), 1920, 1080))
            self.assertEqual(calls, [])
            self.assertFalse(mod.ADAPTIVE_STATE_FILE.exists())

    def test_resize_failure_restores_and_clears_state(self):
        mod = self.mod
        calls = []

        def fake_eval(code):
            calls.append(code)
            if len(calls) == 1:
                return 1, "", "mode rejected"
            return 0, "", ""

        with patch.object(mod, "monitors", return_value=[self.monitor()]), \
             patch.object(mod, "hypr_eval", side_effect=fake_eval):
            self.assertFalse(mod.adaptive_resize_request(self.adaptive_config(), 800, 600))
        self.assertEqual(len(calls), 2)
        self.assertIn('mode = "1920x1080@60"', calls[1])
        self.assertFalse(mod.ADAPTIVE_STATE_FILE.exists())

    def test_wayvnc_args_adaptive_uses_selected_output_and_debug_log(self):
        mod = self.mod
        cfg = self.adaptive_config()
        cfg["network"] = {"bindMode": "custom", "address": "127.0.0.1", "port": 5900}
        cfg["input"] = {"enabled": True, "seat": "", "matchHostKeyboard": False,
                        "xkb": {"layout": "", "variant": "", "model": "", "options": "", "rules": ""}}
        with patch.object(mod, "listen_addresses", return_value=["127.0.0.1"]):
            args = mod.wayvnc_args(cfg)
        self.assertIn("-o", args)
        self.assertEqual(args[args.index("-o") + 1], "DP-2")
        self.assertEqual(args[args.index("-L") + 1], "debug")
        self.assertNotIn("-R", args)

    def test_validation_accepts_adaptive_with_output(self):
        mod = self.mod
        cfg = self.adaptive_config()
        cfg.update({
            "desktopName": "end4-pC",
            "network": {"auth": False, "bindMode": "custom", "address": "127.0.0.1"},
            "behavior": {"logLevel": "warning", "hideScreen": True},
        })
        self.assertEqual(mod.validate(cfg, ""), [])
        cfg["capture"]["output"] = ""
        self.assertTrue(any("capture.output" in e for e in mod.validate(cfg, "")))

    def test_qml_wiring_has_adaptive_capture_option(self):
        root = Path(__file__).resolve().parents[1]
        page = (root / "modules/ii/settings/pages/VncConfig.qml").read_text()
        self.assertIn('Translation.tr("Adaptive (fit device)")', page)
        self.assertIn('value: "adaptive"', page)
        self.assertIn('"single", "adaptive"', page)
        service = (root / "services/Vnc.qml").read_text()
        self.assertIn("property var adaptive", service)
        self.assertIn("root.adaptive = s.adaptive", service)
        readme = (root / "optional/vnc/README.md").read_text()
        self.assertIn("capture.mode = \"adaptive\"", readme)


    def test_fallback_resolution_uses_long_edge_and_phone_aspect(self):
        mod = self.mod
        self.assertEqual(mod.fallback_resolution(self.monitor("DP-2", 1920, 1080), "portrait"), (864, 1920))
        self.assertEqual(mod.fallback_resolution(self.monitor("eDP-1", 1920, 1200), "portrait"), (864, 1920))
        self.assertEqual(mod.fallback_resolution(self.monitor("DP-2", 1920, 1080), "landscape"), (1920, 864))
        self.assertEqual(mod.fallback_resolution(self.monitor("eDP-1", 1920, 1200), "landscape"), (1920, 864))

    def test_portrait_fallback_applies_and_restores_when_enabled(self):
        mod = self.mod
        mon = self.monitor()
        calls = []

        def fake_eval(code):
            calls.append(code)
            return 0, "ok", ""

        with patch.object(mod, "monitors", side_effect=lambda all_monitors=False: [mon]), \
             patch.object(mod, "hypr_eval", side_effect=fake_eval), \
             patch.object(mod, "_ADAPTIVE_CLIENT_ACTIVE", True), \
             patch.object(mod, "_ADAPTIVE_CLIENT_REQUESTED", False):
            self.assertTrue(mod.adaptive_fallback_request(self.adaptive_config()))
            self.assertIn('mode = "864x1920@60"', calls[0])
            state = mod.adaptive_summary()
            self.assertTrue(state["active"])
            self.assertTrue(state["fallback"])
            self.assertIsNone(state["requested"])
            self.assertEqual((state["width"], state["height"]), (864, 1920))
            mod.adaptive_restore()
            self.assertIn('mode = "1920x1080@60"', calls[1])
            self.assertFalse(mod.adaptive_summary()["active"])

    def test_landscape_fallback_applies_until_disconnect(self):
        mod = self.mod
        mon = self.monitor()
        calls = []
        cfg = self.adaptive_config()
        cfg["capture"]["adaptiveFallback"] = "landscape"
        with patch.object(mod, "monitors", return_value=[mon]), \
             patch.object(mod, "hypr_eval", side_effect=lambda c: calls.append(c) or (0, "", "")), \
             patch.object(mod, "_ADAPTIVE_CLIENT_ACTIVE", True), \
             patch.object(mod, "_ADAPTIVE_CLIENT_REQUESTED", False):
            self.assertTrue(mod.adaptive_fallback_request(cfg))
            self.assertIn('mode = "1920x864@60"', calls[0])
            self.assertEqual(mod.adaptive_summary()["orientation"], "landscape")
            mod.adaptive_restore()
            self.assertIn('mode = "1920x1080@60"', calls[-1])

    def test_portrait_fallback_respects_none_and_explicit_request(self):
        mod = self.mod
        cfg = self.adaptive_config()
        cfg["capture"]["adaptiveFallback"] = "none"
        calls = []
        with patch.object(mod, "monitors", return_value=[self.monitor()]), \
             patch.object(mod, "hypr_eval", side_effect=lambda c: calls.append(c) or (0, "", "")), \
             patch.object(mod, "_ADAPTIVE_CLIENT_ACTIVE", True):
            self.assertFalse(mod.adaptive_fallback_request(cfg))
            self.assertEqual(calls, [])
        cfg["capture"]["adaptiveFallback"] = "portrait"
        with patch.object(mod, "_ADAPTIVE_CLIENT_ACTIVE", True), \
             patch.object(mod, "_ADAPTIVE_CLIENT_REQUESTED", True):
            self.assertFalse(mod.adaptive_fallback_request(cfg))

    def test_explicit_resize_overrides_active_fallback_keeping_original_snapshot(self):
        mod = self.mod
        mon = self.monitor()
        calls = []

        def fake_eval(code):
            calls.append(code)
            return 0, "ok", ""

        with patch.object(mod, "monitors", return_value=[mon]), \
             patch.object(mod, "hypr_eval", side_effect=fake_eval), \
             patch.object(mod, "_ADAPTIVE_CLIENT_ACTIVE", True), \
             patch.object(mod, "_ADAPTIVE_CLIENT_REQUESTED", False):
            self.assertTrue(mod.adaptive_fallback_request(self.adaptive_config()))
            fallback_state = mod.adaptive_summary()
            self.assertTrue(fallback_state["fallback"])
            # Monitor now reports the fallback dimensions; the explicit
            # request must replace it using the saved original snapshot.
            mon["width"], mon["height"] = 864, 1920
            self.assertTrue(mod.adaptive_resize_request(self.adaptive_config(), 800, 600))
            self.assertFalse(mod.adaptive_summary()["fallback"])
            self.assertIn('mode = "800x600@60"', calls[-1])
            mod.adaptive_restore()
            self.assertIn('mode = "1920x1080@60"', calls[-1])

    def test_validation_accepts_fallback_values(self):
        mod = self.mod
        cfg = self.adaptive_config()
        cfg.update({
            "desktopName": "end4-pC",
            "network": {"auth": False, "bindMode": "custom", "address": "127.0.0.1"},
            "behavior": {"logLevel": "warning", "hideScreen": True},
        })
        cfg["capture"]["adaptiveFallback"] = "portrait"
        self.assertEqual(mod.validate(cfg, ""), [])
        cfg["capture"]["adaptiveFallback"] = "landscape"
        self.assertEqual(mod.validate(cfg, ""), [])
        cfg["capture"]["adaptiveFallback"] = "none"
        self.assertEqual(mod.validate(cfg, ""), [])
        cfg["capture"]["adaptiveFallback"] = "rotated"
        self.assertTrue(any("adaptiveFallback" in e for e in mod.validate(cfg, "")))

    def test_publish_client_state_carries_adaptive_fields(self):
        mod = self.mod
        mod.save_adaptive_state({
            "modified": True, "target": "DP-2", "width": 864, "height": 1920,
            "requested": None, "fallback": True, "orientation": "portrait",
            "restore": {"mode": "1920x1080@60"}
        })
        mod.publish_client_state(1)
        payload = json.loads(mod.CLIENT_STATE_FILE.read_text())
        self.assertTrue(payload["connected"])
        self.assertTrue(payload["adaptiveActive"])
        self.assertEqual(payload["adaptiveTarget"], "DP-2")
        self.assertEqual(payload["adaptiveWidth"], 864)
        self.assertEqual(payload["adaptiveHeight"], 1920)
        self.assertTrue(payload["adaptiveFallback"])
        self.assertEqual(payload["adaptiveOrientation"], "portrait")

    def test_qml_exposes_fallback_switch_and_brightness_guards(self):
        root = Path(__file__).resolve().parents[1]
        page = (root / "modules/ii/settings/pages/VncConfig.qml").read_text()
        self.assertIn("adaptiveFallback", page)
        self.assertIn('Translation.tr("Fallback orientation")', page)
        service = (root / "services/Vnc.qml").read_text()
        self.assertIn("adaptivePortrait", service)
        self.assertIn("applyAdaptiveLayout", service)
        self.assertIn("bar.vertical", service)
        self.assertIn('"dock.position": "left"', service)
        config = (root / "modules/common/Config.qml").read_text()
        self.assertIn("applyRuntimeOverrides", config)
        self.assertIn("runtimeOverrideBackups", config)
        dock = (root / "modules/ii/dock/Dock.qml").read_text()
        self.assertIn("leftBarInset", dock)
        brightness = (root / "services/Brightness.qml").read_text()
        self.assertIn("hiddenForVnc", brightness)
        self.assertIn("Vnc.clientConnected", brightness)
        readme = (root / "optional/vnc/README.md").read_text()
        self.assertIn("capture.adaptiveFallback", readme)


if __name__ == "__main__":
    unittest.main()
