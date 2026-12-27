#!/usr/bin/env python3
"""Offline tests for VNC hide-screen privacy mode."""

import importlib.machinery
import importlib.util
import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / "optional/vnc/bin/end4pc-vnc"


class FakeActivity:
    def __init__(self, age=99.0):
        self.last_event = time.monotonic() - age


class End4pcVncPrivacyTest(unittest.TestCase):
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
            loader = importlib.machinery.SourceFileLoader("end4pc_vnc_privacy", str(SCRIPT))
            spec = importlib.util.spec_from_loader(loader.name, loader)
            self.mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(self.mod)

    def base_config(self, **behavior):
        return {
            "desktopName": "end4-pC",
            "capture": {"mode": "all"},
            "network": {"auth": False, "bindMode": "custom", "address": "127.0.0.1"},
            "behavior": {"hideScreen": True, **behavior},
        }

    def write_displays(self, primary):
        self.mod.DISPLAY_STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
        self.mod.DISPLAY_STATE_FILE.write_text(json.dumps({"primary": primary}))

    def test_default_is_enabled_and_validation_checks_type(self):
        self.assertIs(self.mod.DEFAULTS["behavior"]["hideScreen"], True)
        self.assertEqual(self.mod.validate(self.base_config(), ""), [])
        errors = self.mod.validate(self.base_config(hideScreen="yes"), "")
        self.assertTrue(any("hideScreen" in e for e in errors), errors)

    def test_primary_output_uses_saved_primary_and_falls_back(self):
        monitors = [
            {"name": "eDP-1"},
            {"name": "DP-2"},
            {"name": "HEADLESS-1"},
            {"name": "DP-3", "disabled": True},
        ]
        with patch.object(self.mod, "monitors", return_value=monitors):
            self.write_displays("DP-2")
            self.assertEqual(self.mod.primary_output_name(), "DP-2")
            self.write_displays("GHOST-1")
            self.assertEqual(self.mod.primary_output_name(), "eDP-1")
            self.write_displays("")

    def test_backlight_blank_and_restore(self):
        root = Path(self.tmp.name) / "backlight"
        dev = root / "amdgpu_bl1"
        dev.mkdir(parents=True)
        card = Path(self.tmp.name) / "card1-eDP-1"
        card.mkdir()
        (dev / "device").symlink_to(card)
        (dev / "brightness").write_text("55776\n")
        info = self.mod.blank_output("eDP-1", backlight_root=root)
        self.assertEqual(info["kind"], "backlight")
        self.assertEqual(info["previous"], 55776)
        self.assertEqual((dev / "brightness").read_text().strip(), "0")
        self.mod.restore_output_blank(info, backlight_root=root)
        self.assertEqual((dev / "brightness").read_text().strip(), "55776")

    def test_blank_uses_gamma_before_dpms_without_backlight(self):
        root = Path(self.tmp.name) / "empty-backlight"
        root.mkdir()
        calls = []
        with patch.object(self.mod, "spawn_gamma_blank",
                          return_value={"kind": "gamma", "output": "DP-2", "pid": 123}), \
             patch.object(self.mod, "hyprctl", side_effect=lambda a: calls.append(a) or (0, "", "")), \
             patch.object(self.mod, "stop_gamma_blank") as stop:
            info = self.mod.blank_output("DP-2", backlight_root=root)
            self.assertEqual(info["kind"], "gamma")
            self.assertEqual(calls, [])
            self.mod.restore_output_blank(info)
            stop.assert_called_once_with(info)

    def test_blank_falls_back_to_dpms_if_gamma_helper_unavailable(self):
        root = Path(self.tmp.name) / "empty-backlight"
        root.mkdir()
        calls = []

        def fake_hyprctl(args):
            calls.append(args)
            return 0, "", ""

        with patch.object(self.mod, "spawn_gamma_blank", return_value=None), \
             patch.object(self.mod, "hyprctl", side_effect=fake_hyprctl):
            info = self.mod.blank_output("DP-2", backlight_root=root)
            self.assertEqual(info, {"kind": "dpms", "output": "DP-2"})
            self.assertIn("disable", calls[-1][-1])
            self.mod.restore_output_blank(info)
            self.assertIn("enable", calls[-1][-1])

    def test_physical_input_devices_skip_virtual_and_power_buttons(self):
        devices = {
            "keyboards": [
                {"name": "at-translated-set-2-keyboard"},
                {"name": "hl-virtual-keyboard-wayvnc"},
                {"name": "ydotoold-virtual-device"},
                {"name": "power-button"},
                {"name": "sleep-button"},
            ],
            "mice": [
                {"name": "uniw0001:00-093a:0255-touchpad"},
                {"name": "unknown-device"},
            ],
            "tablets": [{"name": "Wacom Intuos"}],
            "touch": [{"name": "touchscreen"}],
        }
        names = self.mod.physical_input_device_names(devices)
        self.assertIn("at-translated-set-2-keyboard", names)
        self.assertIn("uniw0001:00-093a:0255-touchpad", names)
        self.assertIn("Wacom Intuos", names)
        self.assertIn("touchscreen", names)
        for skipped in ("hl-virtual-keyboard-wayvnc", "ydotoold-virtual-device",
                        "power-button", "sleep-button", "unknown-device"):
            self.assertNotIn(skipped, names)

    def test_input_device_scan_ignores_virtual_and_audio_nodes(self):
        dev_root = Path(self.tmp.name) / "dev-input"
        sys_root = Path(self.tmp.name) / "sys-input"
        dev_root.mkdir()
        for name, label in (
            ("event0", "AT Translated Set 2 keyboard"),
            ("event1", "ydotoold virtual device"),
            ("event2", "HD-Audio Generic HDMI/DP,pcm=3"),
            ("event3", "UNIW0001:00 093A:0255 Touchpad"),
        ):
            (dev_root / name).write_text("")
            d = sys_root / name / "device"
            d.mkdir(parents=True)
            (d / "name").write_text(label + "\n")
        paths = self.mod.input_device_paths(dev_root, sys_root)
        self.assertEqual([p.name for p in paths], ["event0", "event3"])

    def test_activity_watcher_recent_window(self):
        quiet = FakeActivity(age=99)
        busy = FakeActivity(age=0)
        self.assertFalse(self.mod.local_activity_recent(quiet))
        self.assertTrue(self.mod.local_activity_recent(busy))
        self.assertFalse(self.mod.local_activity_recent(None))

    def test_engage_skips_when_disabled_and_ignores_recent_local_activity(self):
        calls = []
        with patch.object(self.mod, "monitors", return_value=[{"name": "eDP-1"}]), \
             patch.object(self.mod, "blank_output",
                          side_effect=lambda o: calls.append(o) or {"kind": "backlight", "output": o}):
            state = self.mod.engage_privacy(
                self.base_config(hideScreen=False),
                FakeActivity(age=0),
                locked_fn=lambda: False,
            )
            self.assertFalse(state["active"])
            self.assertEqual(state["reason"], "disabled")
            self.assertEqual(calls, [])
        with patch.object(self.mod, "monitors", return_value=[{"name": "eDP-1"}]), \
             patch.object(self.mod, "blank_output",
                          side_effect=lambda o: calls.append(o) or {"kind": "backlight", "output": o}):
            state = self.mod.engage_privacy(
                self.base_config(),
                FakeActivity(age=0),
                locked_fn=lambda: False,
                block_fn=lambda: ["kbd"],
            )
            self.assertTrue(state["active"])
            self.assertEqual(calls, ["eDP-1"])
        self.mod.release_privacy(restore_screen_fn=lambda s: None,
                                 restore_input_fn=lambda n: None)
        self.assertFalse(self.mod.PRIVACY_STATE_FILE.exists())

    def test_engage_holds_existing_lock_screen(self):
        calls = []
        state = self.mod.engage_privacy(
            self.base_config(),
            FakeActivity(age=99),
            locked_fn=lambda: True,
            blank_fn=lambda output: calls.append(output),
            block_fn=lambda: calls.append("block"),
        )
        self.assertTrue(state["active"])
        self.assertEqual(state["mode"], "lock")
        self.assertEqual(calls, [])
        self.assertTrue(self.mod.load_privacy_state()["active"])
        self.mod.release_privacy()
        self.assertFalse(self.mod.PRIVACY_STATE_FILE.exists())

    def test_engage_blanks_primary_and_blocks_input_then_releases(self):
        self.write_displays("eDP-1")
        events = []
        screen_info = lambda output: {"kind": "backlight", "output": output, "device": "amdgpu_bl1", "previous": 50000}
        with patch.object(self.mod, "monitors", return_value=[{"name": "DP-2"}, {"name": "eDP-1"}]):
            state = self.mod.engage_privacy(
                self.base_config(),
                FakeActivity(age=99),
                locked_fn=lambda: False,
                blank_fn=lambda output: events.append(("blank", output)) or screen_info(output),
                block_fn=lambda: events.append(("block", [])) or ["at-translated-set-2-keyboard"],
            )
            self.assertTrue(state["active"])
            self.assertEqual(state["mode"], "black")
            self.assertEqual(state["output"], "eDP-1")
            self.assertEqual(state["outputs"], ["eDP-1", "DP-2"])
            self.assertEqual(events, [("blank", "eDP-1"), ("blank", "DP-2"), ("block", [])])
            saved = self.mod.load_privacy_state()
            self.assertEqual(saved["output"], "eDP-1")
            self.assertEqual(saved["outputs"], ["eDP-1", "DP-2"])
            self.assertEqual(len(saved["screens"]), 2)
            self.assertEqual(saved["devices"], ["at-translated-set-2-keyboard"])
        restored = []
        self.mod.release_privacy(
            restore_screen_fn=lambda screen: restored.append(("screen", screen)),
            restore_input_fn=lambda names: restored.append(("input", names)),
        )
        self.assertEqual(restored, [
            ("screen", screen_info("eDP-1")),
            ("screen", screen_info("DP-2")),
            ("input", ["at-translated-set-2-keyboard"]),
        ])
        self.assertFalse(self.mod.PRIVACY_STATE_FILE.exists())

    def test_publish_client_state_carries_privacy_fields(self):
        self.mod.save_privacy_state({
            "active": True, "mode": "black", "output": "eDP-1",
            "screen": {"kind": "backlight", "device": "x", "previous": 1},
            "devices": [],
        })
        self.mod.publish_client_state(1)
        payload = json.loads(self.mod.CLIENT_STATE_FILE.read_text())
        self.assertTrue(payload["connected"])
        self.assertTrue(payload["screenHidden"])
        self.assertEqual(payload["hideMode"], "black")
        self.assertEqual(payload["hideOutput"], "eDP-1")
        self.assertEqual(payload["hideOutputs"], ["eDP-1"])

    def test_secret_not_printed_and_no_direct_state_on_fresh_module(self):
        self.assertFalse(self.mod.PRIVACY_STATE_FILE.exists())
        self.assertNotIn("hidden", self.mod.validate(self.base_config(), ""))

    def test_qml_and_lock_screen_wiring(self):
        root = Path(__file__).resolve().parents[1]
        lock = (root / "modules/ii/lock/Lock.qml").read_text()
        # Lock must cover the screen, not swap workspaces or jump to the last
        # workspace on unlock.
        self.assertNotIn("pushWorkspaces", lock)
        self.assertNotIn("nearestEmptyWorkspace", lock)
        self.assertNotIn("last = true", lock)
        self.assertIn("preLockWindowAddress", lock)
        self.assertIn('address:${address}', lock)
        background = (root / "modules/ii/background/Background.qml").read_text()
        self.assertIn("GlobalStates.screenLocked ? WlrLayer.Overlay : WlrLayer.Bottom", background)
        self.assertIn(": !GlobalStates.screenLocked", background)
        self.assertIn("!bgRoot.wallpaperSuppressed && !GlobalStates.screenLocked", background)
        vnc_page = (root / "modules/ii/settings/pages/VncConfig.qml").read_text()
        self.assertIn('Translation.tr("Hide the screen while a client is connected")', vnc_page)
        self.assertIn('behavior.hideScreen', vnc_page)
        vnc_service = (root / "services/Vnc.qml").read_text()
        self.assertIn("property bool screenHidden", vnc_service)
        self.assertIn("root.screenHidden = !!data.screenHidden", vnc_service)
        controller = SCRIPT.read_text()
        self.assertIn('"hideScreen": True', controller)
        self.assertIn("def engage_privacy", controller)
        self.assertIn("def release_privacy", controller)
        self.assertIn("def session_locked", controller)
        self.assertIn("def spawn_gamma_blank", controller)
        self.assertIn("def grab_local_input", controller)
        self.assertIn("EVIOCGRAB", controller)


if __name__ == "__main__":
    unittest.main()
