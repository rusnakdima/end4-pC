#!/usr/bin/env python3
"""Regression tests for GUI apps launched from the global search launcher.

Quickshell can inherit an empty DISPLAY and no XAUTHORITY from the user
manager (the session env refresh runs after the shell starts). X11/Electron
apps (YouTube Music, Antigravity, Outlook) then exit instantly with
"Missing X server or $DISPLAY" when started from search. App results must be
launched through scripts/launch-gui-app.sh, which sources scripts/gui-env.sh
before exec'ing the app.
"""

import os
import subprocess
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(relative):
    return (REPO / relative).read_text(encoding="utf-8")


def wait_for_file(path: Path, timeout: float = 5.0) -> str:
    """A transient systemd unit writes asynchronously; wait for its marker."""
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if path.exists() and path.stat().st_size > 0:
            return path.read_text(encoding="utf-8").strip()
        time.sleep(0.1)
    return path.read_text(encoding="utf-8").strip() if path.exists() else ""


class LauncherWiringTests(unittest.TestCase):
    def test_app_results_use_gui_env_wrapper(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn('Quickshell.shellPath("scripts/launch-gui-app.sh")', text)
        self.assertIn("function guiLaunchArgs(command)", text)
        self.assertIn("root.guiLaunchArgs(entry.command)", text)
        self.assertNotIn("entry.execute()", text)

    def test_app_actions_use_gui_env_wrapper(self):
        text = source("services/LauncherSearch.qml")
        self.assertIn("root.guiLaunchArgs(action.command)", text)
        self.assertNotIn("action.execute()", text)

    def test_terminal_apps_also_get_gui_env(self):
        text = source("services/LauncherSearch.qml")
        self.assertEqual(text.count('root.guiLaunchArgs(["bash", "-c", terminalCommand])'), 2)


class GuiEnvWrapperTests(unittest.TestCase):
    def test_wrapper_is_executable(self):
        wrapper = REPO / "scripts/launch-gui-app.sh"
        self.assertTrue(wrapper.exists())
        self.assertTrue(os.access(wrapper, os.X_OK))

    def test_wrapper_sources_gui_env_before_exec(self):
        text = source("scripts/launch-gui-app.sh")
        self.assertIn('. "$script_dir/gui-env.sh"', text)
        self.assertIn('exec "$@"', text)
        self.assertLess(text.index('gui-env.sh'), text.index('exec "$@"'))

    def test_wrapper_uses_own_systemd_unit(self):
        text = source("scripts/launch-gui-app.sh")
        self.assertIn("systemd-run --user --collect", text)
        self.assertLess(text.index("systemd-run --user --collect"), text.index('exec "$@"'))

    def test_wrapper_launches_codium_in_a_scope(self):
        # VSCodium's renderer fails to launch inside a transient service
        # unit (launch-failed 1002, then SIGTRAP), so codium must go
        # through a --scope unit; other apps keep the service unit.
        text = source("scripts/launch-gui-app.sh")
        self.assertIn('codium | vscodium', text)
        self.assertIn('systemd-run --user --scope --collect "${gui_env_args[@]}" "$@"', text)

    def test_wrapper_forwards_resolved_display_env(self):
        # systemd-run ignores the caller's environment, so the values
        # gui-env.sh resolves must be passed with --setenv or the app gets
        # the user manager's cached (possibly stale) display.
        text = source("scripts/launch-gui-app.sh")
        self.assertIn('"--setenv=', text)
        self.assertIn("systemd-run --user --collect \"${gui_env_args[@]}\" \"$@\"", text)
        for name in ("DISPLAY", "XAUTHORITY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR"):
            self.assertIn(name, text)

    @unittest.skipUnless(os.geteuid() == 1000, "needs the live session user's systemd bus")
    def test_wrapper_app_is_outside_shell_cgroup(self):
        """A launcher-opened app must not share the Quickshell cgroup."""
        import tempfile

        wrapper = REPO / "scripts/launch-gui-app.sh"
        with tempfile.NamedTemporaryFile(prefix="end4pc-cgroup-", delete=False) as marker:
            marker_path = marker.name
        env = dict(os.environ)
        env.update({
            "DISPLAY": "",
            "WAYLAND_DISPLAY": "wayland-1",
            "XDG_RUNTIME_DIR": "/run/user/1000",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus",
        })
        try:
            result = subprocess.run(
                ["bash", str(wrapper), "bash", "-c",
                 f'cat /proc/self/cgroup > {marker_path}'],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            cgroup = wait_for_file(Path(marker_path))
            self.assertIn("/app.slice/", cgroup)
            self.assertNotIn("session-", cgroup)
        finally:
            Path(marker_path).unlink(missing_ok=True)

    @unittest.skipUnless(os.geteuid() == 1000, "needs the live session user's X sockets")
    def test_wrapper_repairs_empty_display(self):
        import tempfile

        wrapper = REPO / "scripts/launch-gui-app.sh"
        with tempfile.NamedTemporaryFile(prefix="end4pc-env-", delete=False) as marker:
            marker_path = marker.name
        env = {
            "PATH": "/usr/bin:/bin",
            "HOME": "/home/dmitriy",
            "DISPLAY": "",
            "XDG_RUNTIME_DIR": "/run/user/1000",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus",
        }
        try:
            result = subprocess.run(
                [
                    "bash", str(wrapper), "bash", "-c",
                    f'printf "%s|%s" "${{DISPLAY:-}}" "${{XAUTHORITY:-}}" > {marker_path}',
                ],
                env=env,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            values = wait_for_file(Path(marker_path))
            display, xauth = values.split("|", 1)
            self.assertTrue(display.startswith(":"), values)
            self.assertTrue(xauth.endswith("/.Xauthority"), values)
        finally:
            Path(marker_path).unlink(missing_ok=True)


if __name__ == "__main__":
    unittest.main()
