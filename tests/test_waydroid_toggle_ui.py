#!/usr/bin/env python3
"""Real mouse-click test of the Waydroid quick toggle on a separate display.

Boots the hosted Quickshell harness on Xvfb :99 with a stubbed `waydroid`
binary and stub start-helper, then lets tst_waydroid_toggle_click.qml
mouse-click the actual AndroidWaydroidToggle delegate (small and expanded)
and assert start/stop transitions through the real service. The user's
live desktop session is never touched, and in a normal suite run the QML
test skips itself (WAYDROID_UI_TEST_STUB unset).
"""

import os
import re
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]

WAYDROID_STUB = """#!/bin/bash
printf 'waydroid %s\\n' "$*" >> "$WAYDROID_STUB_LOG"
state="$WAYDROID_STUB_STATE"
cur=$(cat "$state" 2>/dev/null || echo STOPPED)
case "$1" in
  status)
    if [[ "$cur" == RUNNING ]]; then
      printf 'Session:\\tRUNNING\\nContainer:\\tRUNNING\\nVendor type:\\tMAINLINE\\n'
    else
      printf 'Session:\\tSTOPPED\\nVendor type:\\tMAINLINE\\n'
    fi ;;
  session)
    if [[ "$2" == stop ]]; then printf STOPPED > "$state"; fi
    if [[ "$2" == start ]]; then printf RUNNING > "$state"; fi ;;
  prop)
    if [[ "$cur" == RUNNING ]]; then echo 1; else echo 0; fi ;;
  show-full-ui) : ;;
esac
exit 0
"""

HELPER_STUB = """#!/bin/bash
printf 'helper-start\\n' >> "$WAYDROID_STUB_LOG"
printf RUNNING > "$WAYDROID_STUB_STATE"
exit 0
"""


@unittest.skipUnless(shutil.which("Xvfb"), "Xvfb required for display :99")
@unittest.skipUnless(shutil.which("qs"), "quickshell (qs) required")
class WaydroidToggleUiTest(unittest.TestCase):
    def setUp(self):
        if Path("/tmp/.X11-unix/X99").exists():
            self.skipTest("display :99 already in use")
        self.tmp = tempfile.TemporaryDirectory(prefix="end4pc-waydroid-ui-")
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)

        self.stub_bin = self.root / "bin"
        self.stub_bin.mkdir()
        waydroid = self.stub_bin / "waydroid"
        waydroid.write_text(WAYDROID_STUB)
        waydroid.chmod(0o755)

        self.home = self.root / "home"
        helper = self.home / ".local" / "bin" / "waydroid-user-start"
        helper.parent.mkdir(parents=True)
        helper.write_text(HELPER_STUB)
        helper.chmod(0o755)

        self.config_root = self.root / "config"
        (self.config_root / "illogical-impulse").mkdir(parents=True)
        (self.config_root / "illogical-impulse" / "user-overrides.json").write_text("{}\n")
        (self.config_root / "quickshell" / "end4-pC" / "state" / "config").mkdir(parents=True)

        self.runtime = self.root / "runtime"
        self.runtime.mkdir()
        os.chmod(self.runtime, 0o700)

        self.state = self.root / "waydroid-state"
        self.state.write_text("RUNNING")
        self.log = self.root / "waydroid.log"
        self.log.write_text("")

        self.xvfb = None

    def start_xvfb(self):
        self.xvfb = subprocess.Popen(
            ["Xvfb", ":99", "-screen", "0", "1280x800x24"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(self.stop_xvfb)
        for _ in range(50):
            if Path("/tmp/.X11-unix/X99").exists():
                return
            time.sleep(0.1)
        self.fail("Xvfb :99 did not come up")

    def stop_xvfb(self):
        if self.xvfb is not None:
            self.xvfb.terminate()
            try:
                self.xvfb.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.xvfb.kill()

    def test_tile_clicks_toggle_stub_session(self):
        self.start_xvfb()
        env = dict(os.environ)
        env.pop("WAYLAND_DISPLAY", None)
        env.update({
            "HOME": str(self.home),
            "PATH": f"{self.stub_bin}:{env['PATH']}",
            "DISPLAY": ":99",
            "QT_QPA_PLATFORM": "xcb",
            "XDG_RUNTIME_DIR": str(self.runtime),
            "END4PC_CONFIG_ROOT": str(self.config_root),
            "WAYDROID_UI_TEST_STUB": "1",
            "WAYDROID_STUB_STATE": str(self.state),
            "WAYDROID_STUB_LOG": str(self.log),
        })
        proc = subprocess.run(
            ["qs", "-p", "tests/shell-tests"],
            cwd=REPO, env=env, capture_output=True, text=True, timeout=300)
        out = proc.stdout + proc.stderr

        result = re.search(r"SHELL_TEST_RESULT passed=(\d+) failed=(\d+)", out)
        self.assertIsNotNone(result, "harness never reported a result line:\n" + out[-3000:])
        m = re.search(r"TESTFILE tst_waydroid_toggle_click\.qml passed=(\d+) failed=(\d+)", out)
        self.assertIsNotNone(m, "toggle click test file never reported:\n" + out[-3000:])
        self.assertGreaterEqual(int(m.group(1)), 2, out[-3000:])
        self.assertEqual(int(m.group(2)), 0, out[-3000:])

        calls = self.log.read_text().splitlines()
        self.assertGreaterEqual(sum(c == "waydroid session stop" for c in calls), 3, calls)
        self.assertGreaterEqual(sum(c == "helper-start" for c in calls), 2, calls)
        # A tile-initiated start means show/start: exactly one full-UI launch,
        # after a helper start and before the final stop. Plain service
        # start() calls and stop clicks must not open the UI.
        show_at = [i for i, c in enumerate(calls) if c == "waydroid show-full-ui"]
        self.assertEqual(len(show_at), 1, calls)
        self.assertLess(calls.index("helper-start"), show_at[0])
        self.assertLess(show_at[0], len(calls) - 1 - calls[::-1].index("waydroid session stop"))


if __name__ == "__main__":
    unittest.main()
