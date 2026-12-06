import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATE = ROOT / "defaults/hypr/hypr-persist.toml"


class PersistTerminalExclusionTest(unittest.TestCase):
    def test_kitty_is_excluded_from_session_restore(self):
        # hypr-persist reapplies the saved fullscreen flag when a window of
        # a tracked class spawns. A maximized kitty therefore reopens over
        # every app until the user unmaximizes it. Excluding the terminal
        # keeps new windows tiled; SUPER+D still maximizes on demand.
        text = TEMPLATE.read_text()
        match = re.search(r"exclude\s*=\s*\[([\s\S]*?)\]", text)
        self.assertIsNotNone(match)
        self.assertIn('"^kitty$"', match.group(1))


if __name__ == "__main__":
    unittest.main()
