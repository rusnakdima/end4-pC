#!/usr/bin/env python3
"""reload-shell.sh must not wait for an IPC reply from a reloading engine."""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = (ROOT / "scripts/hyprland/reload-shell.sh").read_text()


class ReloadShellTest(unittest.TestCase):
    def test_reload_request_is_fire_and_forget(self):
        # Quickshell.reload(true) closes the IPC socket before replying, so a
        # synchronous call hangs sync.sh for the whole engine restart.
        self.assertIn("call wallpapers reloadShell", SCRIPT)
        self.assertRegex(SCRIPT, r"reloadShell[^\n]*&")
        self.assertIn("timeout 5", SCRIPT)

    def test_lock_check_happens_before_the_reload_request(self):
        self.assertLess(SCRIPT.index("call lock status"),
                        SCRIPT.index("call wallpapers reloadShell"))


if __name__ == "__main__":
    unittest.main()
