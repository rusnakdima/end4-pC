import importlib.util
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATCH_SCRIPT = ROOT / "scripts/hyprland/patch-terminal-rules.py"


def load_patch():
    spec = importlib.util.spec_from_file_location("patch_terminal_rules", PATCH_SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class TerminalWindowRuleTest(unittest.TestCase):
    def test_patch_adds_tiled_non_fullscreen_kitty_rule_once(self):
        patch = load_patch().patch
        original = 'hl.window_rule({ match = { class = "^zen$" }, float = true })\n'

        first, count = patch(original)
        self.assertEqual(count, 1)
        self.assertIn(original.strip(), first)
        self.assertIn('match = { class = "^kitty$" }', first)
        self.assertIn("tile = true", first)
        self.assertIn("fullscreen = false", first)
        self.assertIn('fullscreen_state = "0"', first)

        second, count = patch(first)
        self.assertEqual(count, 0)
        self.assertEqual(second, first)
        self.assertEqual(first.count("end4-pC terminal window rules (managed)"), 1)


if __name__ == "__main__":
    unittest.main()
