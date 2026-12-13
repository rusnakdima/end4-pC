import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATE = ROOT / "defaults/hypr/hypr-persist.toml"


class PersistTerminalExclusionTest(unittest.TestCase):
    def test_kitty_is_excluded_from_daemon_restore(self):
        # hypr-persist reapplies the saved fullscreen flag when a window of
        # a tracked class spawns. A maximized kitty therefore reopens over
        # every app until the user unmaximizes it. Excluding the terminal
        # from the daemon keeps new windows tiled and prevents the daemon
        # from double-launching windows the custom layer restores;
        # SUPER+D still maximizes on demand.
        text = TEMPLATE.read_text()
        match = re.search(r"exclude\s*=\s*\[([\s\S]*?)\]", text)
        self.assertIsNotNone(match)
        self.assertIn('"^kitty$"', match.group(1))

    def test_terminal_restore_is_handled_by_the_custom_layer(self):
        # Excluded from the daemon does not mean never restored: sessionctl
        # records open kitty windows (fullscreen stripped) at save/prepare
        # time and periodically, and reconcile relaunches them silently.
        sessionctl = (ROOT / "scripts/hypr-session-restore/sessionctl.sh").read_text()
        layout = (ROOT / "scripts/hypr-session-restore/layout.py").read_text()
        self.assertIn("inject-terminal", sessionctl)
        self.assertIn("snapshot-terminal", sessionctl)
        self.assertIn("def terminal_windows", layout)


if __name__ == "__main__":
    unittest.main()
