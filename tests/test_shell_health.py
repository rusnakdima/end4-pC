"""The shell must never run without a valid Hyprland session env.

Incident (2026-12-11): manually relaunched Quickshell instances lacked
HYPRLAND_INSTANCE_SIGNATURE, so workspace tracking broke silently
(both monitors showed workspace 1, launcher workspace content empty,
Alt+Tab window switcher dead) while the shell looked alive. These
checks pin the preventive system: an env-correct launcher used by
autostart, a health check with a guarded --fix, and a systemd timer.
"""

import os
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LAUNCHER = ROOT / "scripts/quickshell-launch.sh"
HEALTH = ROOT / "scripts/health-check.sh"
SERVICE = ROOT / "systemd/user/end4pc-shell-health.service"
TIMER = ROOT / "systemd/user/end4pc-shell-health.timer"


class ShellHealthTest(unittest.TestCase):
    def test_launcher_discovers_live_signature_and_guards_singleton(self):
        self.assertTrue(LAUNCHER.is_file())
        self.assertTrue(os.access(LAUNCHER, os.X_OK))
        text = LAUNCHER.read_text()
        self.assertIn("HYPRLAND_INSTANCE_SIGNATURE", text)
        self.assertIn(".socket.sock", text)
        self.assertIn("qs -n -p", text)

    def test_health_check_covers_the_incident_symptoms(self):
        self.assertTrue(HEALTH.is_file())
        self.assertTrue(os.access(HEALTH, os.X_OK))
        text = HEALTH.read_text()
        for needle in ("windowSwitcherNext", "voiceAssistantToggle",
                       "has no live .socket.sock", "--fix", "locked"):
            self.assertIn(needle, text)

    def test_systemd_timer_runs_health_check_periodically(self):
        self.assertTrue(SERVICE.is_file())
        self.assertTrue(TIMER.is_file())
        service = SERVICE.read_text()
        self.assertIn("health-check.sh", service)
        # Report-only: the timer must not restart the shell on its own.
        exec_start = [line for line in service.splitlines() if line.startswith("ExecStart=")]
        self.assertTrue(exec_start)
        self.assertNotIn("--fix", " ".join(exec_start))
        timer = TIMER.read_text()
        self.assertIn("OnUnitActiveSec", timer)
        self.assertIn("end4pc-shell-health.service", timer)


if __name__ == "__main__":
    unittest.main()
