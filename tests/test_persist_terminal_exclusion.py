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

    def test_zen_and_greeter_are_excluded_and_restore_is_quiet(self):
        # zen excluded: the daemon launched it once per saved window and
        # the racing instances duplicated every window; the custom layer
        # records its placement periodically and launches it once,
        # silently. The greeter is not a user-session window; tracked
        # greeter entries otherwise relaunch sddm-greeter-qt6 at login.
        # restore_layout off: the upstream layout reconstruction switches
        # workspaces and focuses windows; the simple restore execs on the
        # saved workspace silently, which is the quiet behaviour wanted.
        text = TEMPLATE.read_text()
        match = re.search(r"exclude\s*=\s*\[([\s\S]*?)\]", text)
        self.assertIsNotNone(match)
        self.assertIn('"^zen$"', match.group(1))
        self.assertIn('"^sddm-greeter.*"', match.group(1))
        self.assertRegex(text, r"restore_layout\s*=\s*false")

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
