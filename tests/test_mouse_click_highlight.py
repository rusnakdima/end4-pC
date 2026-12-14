#!/usr/bin/env python3
"""Static tests for the PowerToys-style mouse click ripple feature."""

import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(rel):
    return (REPO / rel).read_text(encoding="utf-8")


class MouseClickHighlightConfigTest(unittest.TestCase):
    def test_config_and_settings_toggle_share_one_option(self):
        config = source("modules/common/Config.qml")
        tools = source("modules/ii/settings/pages/ToolsConfig.qml")
        self.assertIn("property bool mouseClickRipple: false", config)
        self.assertIn("Config.options.overlay.mouseClickRipple", tools)
        self.assertIn("Mouse click ripple", source("translations/en_US.json"))


class MouseClickBindsTest(unittest.TestCase):
    def binds(self):
        import json
        return json.loads(source("defaults/hyprland/keybinds.json"))["binds"]

    def by_combo(self):
        return {b.get("combo", ""): b for b in self.binds()}

    def test_both_mouse_binds_are_non_consuming(self):
        combos = self.by_combo()
        for combo in ("mouse:272", "mouse:273"):
            self.assertIn(combo, combos)
            self.assertIs(combos[combo].get("options", {}).get("non_consuming"), True)

    def test_toggle_bind_is_super_shift_h(self):
        combos = self.by_combo()
        self.assertIn("SUPER + SHIFT + H", combos)
        self.assertEqual(
            combos["SUPER + SHIFT + H"]["dispatch"]["arg"]["value"],
            "quickshell:mouseClickRipple:toggle",
        )

    def test_generated_code_has_no_monitor_names(self):
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / "main.lua"
            custom = Path(tmp) / "custom.lua"
            commands = Path(tmp) / "commands.json"
            subprocess.run([
                "python3", str(REPO / "scripts/hyprland/generate_keybinds.py"),
                "--catalog", str(REPO / "defaults/hyprland/keybinds.json"),
                "--main-out", str(main), "--custom-out", str(custom),
                "--commands-out", str(commands),
            ], check=True, capture_output=True)
            generated = main.read_text() + custom.read_text()
        for name in ("DP-", "eDP-", "HDMI-"):
            self.assertNotIn(name, generated)
        self.assertIn('hl.bind("mouse:272"', generated)
        self.assertIn('hl.bind("mouse:273"', generated)
        self.assertIn("non_consuming = true", generated)
        self.assertIn("quickshell:mouseClickRipple:toggle", generated)


class MouseClickServiceTest(unittest.TestCase):
    def service(self):
        return source("services/MouseClickHighlight.qml")

    def test_service_registers_three_global_shortcuts(self):
        text = self.service()
        for name in ("mouseClickRipple:left", "mouseClickRipple:right",
                     "mouseClickRipple:toggle"):
            self.assertIn('name: "%s"' % name, text)

    def test_service_reads_cursor_from_hyprctl(self):
        self.assertIn('command: ["hyprctl", "-j", "cursorpos"]', self.service())

    def test_service_exposes_position_button_and_sequence(self):
        text = self.service()
        for needle in ("property int sequence", "property string button",
                       "property var position", "function toggle()"):
            self.assertIn(needle, text)


class MouseClickOverlayTest(unittest.TestCase):
    def overlay(self):
        return source("modules/ii/utilities/MouseClickRipple.qml")

    def test_overlay_is_click_through(self):
        text = self.overlay()
        for needle in ("mask: Region { item: null }",
                       "WlrLayershell.keyboardFocus: WlrKeyboardFocus.None",
                       "WlrLayershell.layer: WlrLayer.Overlay"):
            self.assertIn(needle, text)

    def test_overlay_uses_global_coordinates_and_distinct_colors(self):
        text = self.overlay()
        self.assertIn("screen?.x", text)
        self.assertIn("screen?.y", text)
        self.assertIn("mouseClickRipplePrimaryColor", text)
        self.assertIn("mouseClickRippleSecondaryColor", text)
        self.assertNotIn("colPrimary", text)
        self.assertNotIn("colSecondary", text)

    def test_default_click_colors_are_powertoys_green_and_blue(self):
        config = source("modules/common/Config.qml")
        self.assertIn('property string mouseClickRipplePrimaryColor: "#A6BFFF00"', config)
        self.assertIn('property string mouseClickRippleSecondaryColor: "#A600BFFF"', config)

    def test_both_families_load_the_overlay(self):
        for family in ("panelFamilies/IllogicalImpulseFamily.qml",
                       "panelFamilies/WaffleFamily.qml"):
            self.assertIn("PanelLoader { component: MouseClickRipple", source(family))


class MouseClickGestureTest(unittest.TestCase):
    def service(self):
        return source("services/MouseClickHighlight.qml")

    def test_service_registers_three_finger_shortcuts(self):
        text = self.service()
        for name in ("mouseClickRipple:finger3", "mouseClickRipple:finger4",
                     "mouseClickRipple:finger5"):
            self.assertIn('name: "%s"' % name, text)

    def test_three_distinct_gesture_colors_are_configurable(self):
        config = source("modules/common/Config.qml")
        overlay = source("modules/ii/utilities/MouseClickRipple.qml")
        for n in (3, 4, 5):
            self.assertIn("property string mouseClickRippleFinger%dColor" % n, config)
            self.assertIn("mouseClickRippleFinger%dColor" % n, overlay)

    def test_finger_colors_are_distinct_from_click_colors(self):
        # 1/2-finger clicks and 3/4-finger taps must not share a color, or a
        # recording cannot tell them apart. Every count gets its own hue
        # (values pinned here; Config.qml and system-config.json must match).
        import json
        import re

        def colors_from_qml():
            text = source("modules/common/Config.qml")
            found = {}
            for name in ("Primary", "Secondary", "Finger3", "Finger4", "Finger5"):
                m = re.search(r'mouseClickRipple%sColor: "(#[0-9A-Fa-f]{8})"' % name, text)
                self.assertIsNotNone(m, name)
                found[name] = m.group(1)
            return found

        def colors_from_json():
            overlay = json.loads(source("defaults/system-config.json"))["overlay"]
            return {
                "Primary": overlay["mouseClickRipplePrimaryColor"],
                "Secondary": overlay["mouseClickRippleSecondaryColor"],
                "Finger3": overlay["mouseClickRippleFinger3Color"],
                "Finger4": overlay["mouseClickRippleFinger4Color"],
                "Finger5": overlay["mouseClickRippleFinger5Color"],
            }

        expected = {
            "Primary": "#A6BFFF00",
            "Secondary": "#A600BFFF",
            "Finger3": "#A6FFD600",
            "Finger4": "#A6FF6BD5",
            "Finger5": "#A6B388FF",
        }
        self.assertEqual(colors_from_qml(), expected)
        self.assertEqual(colors_from_json(), expected)
        self.assertEqual(len(set(expected.values())), 5)

    def test_overlay_ring_grows_larger_with_finger_count(self):
        text = source("modules/ii/utilities/MouseClickRipple.qml")
        self.assertIn('case "finger3": return 1.15', text)
        self.assertIn('case "finger4": return 1.3', text)
        self.assertIn('case "finger5": return 1.45', text)
        self.assertIn("to: ripple.targetScale", text)

    def test_gesture_patch_is_wired_into_deploy(self):
        deploy = source("scripts/hypr-session-restore/deploy.sh")
        patch = source("scripts/hyprland/patch-click-gestures.py")
        self.assertIn("patch-click-gestures.py", deploy)
        for n in (3, 4, 5):
            self.assertIn('fingers = %d' % n, patch)
        self.assertIn('mods = "ALT"', patch)
        self.assertIn("pcall", patch)
        self.assertIn('quickshell:mouseClickRipple:finger" .. fingers', patch)


if __name__ == "__main__":
    unittest.main()
