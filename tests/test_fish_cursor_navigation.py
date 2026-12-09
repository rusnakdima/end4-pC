#!/usr/bin/env python3
"""Fish cursor navigation: Alt steps path components, Ctrl words, Shift tokens."""

import os
import pty
import re
import select
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FISH_FILE = ROOT / "dots/.config/fish/conf.d/cursor-navigation.fish"
FISH = shutil.which("fish")

EXPECTED_BINDS = (
    (r"\e\[1\;3D", "backward-path-component"),
    (r"\e\[1\;3C", "forward-path-component"),
    (r"\e\[1\;5D", "backward-bigword"),
    (r"\e\[1\;5C", "forward-bigword"),
    (r"\e\[1\;2D", "backward-token"),
    (r"\e\[1\;2C", "forward-token"),
)


@unittest.skipUnless(FISH, "fish is not installed")
class FishCursorNavigationTests(unittest.TestCase):
    def test_conf_d_file_defines_all_six_bindings(self):
        self.assertTrue(FISH_FILE.is_file(), f"missing {FISH_FILE}")
        with tempfile.TemporaryDirectory(prefix="opencode-fish-") as tmp:
            confd = Path(tmp) / "fish" / "conf.d"
            confd.mkdir(parents=True)
            (confd / FISH_FILE.name).symlink_to(FISH_FILE)
            env = os.environ.copy()
            env["XDG_CONFIG_HOME"] = tmp
            result = subprocess.run(
                [FISH, "-i", "-c", "bind --color never -M default"],
                capture_output=True, text=True, env=env,
            )
        self.assertEqual(result.returncode, 0, result.stderr)
        for sequence, function in EXPECTED_BINDS:
            with self.subTest(bind=f"{sequence} -> {function}"):
                self.assertIn(f"bind {sequence} {function}", result.stdout)

    def test_alt_ctrl_and_shift_cursor_motions(self):
        # Drives a real fish reader in a pty and reads back commandline -C after
        # each keypress via a probe binding (ctrl-x).
        pid, master = pty.fork()
        if pid == 0:
            env = os.environ.copy()
            env["TERM"] = "dumb"
            env["XDG_CONFIG_HOME"] = tempfile.mkdtemp(prefix="opencode-fish-pty-")
            os.execve(FISH, [FISH, "--no-config", "-i"], env)

        def read_for(seconds):
            buf = b""
            end = time.time() + seconds
            while time.time() < end:
                ready, _, _ = select.select([master], [], [], 0.05)
                if ready:
                    try:
                        buf += os.read(master, 65536)
                    except OSError:
                        break
            return buf.decode("utf-8", "replace")

        def send(data, pause=0.2):
            os.write(master, data)
            time.sleep(pause)
            return read_for(pause)

        def cursor_position(label):
            out = send(b"\x18", 0.25)
            matches = re.findall(r"@POS=(\d+)", out)
            self.assertTrue(matches, f"{label}: no probe output in {out!r}")
            return int(matches[-1])

        try:
            read_for(0.6)
            send(f"source {FISH_FILE}\n".encode())
            send(b"bind ctrl-x 'echo @POS=(commandline -C)'\n")
            send(b"cd /home/user/proj")
            self.assertEqual(cursor_position("end"), 18)
            positions = []
            for _ in range(3):
                send(b"\x1b[1;3D")  # Alt+Left
                positions.append(cursor_position("Alt+Left"))
            # /home/user/proj -> /home/user -> /home -> path token start
            self.assertEqual(positions, [14, 9, 4])
            positions = []
            for _ in range(2):
                send(b"\x1b[1;5D")  # Ctrl+Left
                positions.append(cursor_position("Ctrl+Left"))
            # whole path token, then the 'cd' argument
            self.assertEqual(positions, [3, 0])

            # Shift+Left steps whole command tokens, keeping a quoted argument
            # as one segment (unlike Ctrl's whitespace-delimited words).
            send(b"\x15")  # ctrl-u: clear the line
            line = 'rg -n "hello world" /home/user/proj | head -20'
            send(line.encode())
            self.assertEqual(cursor_position("token line end"), len(line))
            positions = []
            for _ in range(4):
                send(b"\x1b[1;2D")  # Shift+Left
                positions.append(cursor_position("Shift+Left"))
            self.assertEqual(positions, [43, 38, 20, 6])
        finally:
            try:
                os.kill(pid, signal.SIGTERM)
                os.waitpid(pid, 0)
            except (ProcessLookupError, ChildProcessError):
                pass
            os.close(master)


if __name__ == "__main__":
    unittest.main()
