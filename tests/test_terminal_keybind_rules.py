import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "defaults/hyprland/keybinds.json"
TERMINAL_IDS = ("apps", "apps-2", "apps-3")


class TerminalKeybindRulesTest(unittest.TestCase):
    def setUp(self):
        catalog = json.loads(CATALOG.read_text())
        self.binds = {b["id"]: b for b in catalog["binds"]}

    def test_terminal_binds_launch_kitty_with_tiled_exec_rules(self):
        # Per-exec rules keep a new terminal tiled when the focused window is
        # maximized, without a global kitty window rule in rules.lua.
        for bind_id in TERMINAL_IDS:
            with self.subTest(bind=bind_id):
                bind = self.binds[bind_id]
                self.assertEqual(bind["dispatch"]["kind"], "raw")
                code = bind["code"]
                self.assertIn('hl.dsp.exec_cmd("kitty"', code)
                self.assertIn("tile = true", code)
                self.assertIn("fullscreen = false", code)
                self.assertIn('fullscreen_state = "0"', code)


if __name__ == "__main__":
    unittest.main()
