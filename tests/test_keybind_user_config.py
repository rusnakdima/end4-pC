#!/usr/bin/env python3
"""The generator must accept the whole keybind overlay from the user config."""

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
GENERATOR = REPO / "scripts/hyprland/generate_keybinds.py"
CATALOG = REPO / "defaults/hyprland/keybinds.json"


class KeybindUserConfigTests(unittest.TestCase):
    def test_user_config_overlay_is_generated_once(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "main.lua"
            custom = Path(tmp) / "custom.lua"
            commands = Path(tmp) / "commands.json"
            user = Path(tmp) / "user-overrides.json"
            user.write_text(json.dumps({
                "keybinds": {
                    "overrides": {"apps-4": {
                        "dispatch": {"kind": "command", "id": "apps-4", "command": "thunar"}
                    }},
                    "adds": [{"id": "custom-1", "name": "Custom", "combo": "SUPER + ALT + Y",
                              "dispatch": {"kind": "command", "id": "custom-1", "command": "kitty"}}],
                    "disabled": [], "seriesOverrides": {}
                }
            }), encoding="utf-8")
            cmd = ["python3", str(GENERATOR), "--catalog", str(CATALOG),
                   "--user-config", str(user),
                   "--main-out", str(out), "--custom-out", str(custom),
                   "--commands-out", str(commands)]
            first = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(first.returncode, 0, first.stderr)
            text = custom.read_text(encoding="utf-8")
            self.assertIn("thunar", commands.read_text(encoding="utf-8"))
            self.assertIn("SUPER + ALT + code:29", text)
            subprocess.run(cmd, capture_output=True, text=True, check=True)
            self.assertEqual(custom.read_text(encoding="utf-8"), text)


if __name__ == "__main__":
    unittest.main()
