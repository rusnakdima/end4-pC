#!/usr/bin/env python3
"""The lock guard must address the running QuickShell instance by id."""

import importlib.machinery
import importlib.util
import pathlib
import subprocess
import unittest
from unittest import mock

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "scripts/lock/end4pc-lock-guard"


def load_guard():
    loader = importlib.machinery.SourceFileLoader("end4pc_lock_guard", str(SCRIPT))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class IpcStatusTest(unittest.TestCase):
    def test_uses_running_instance_id(self):
        guard = load_guard()
        listing = (
            "Instance r23gbhn2pt:\n"
            "  Process ID: 750483\n"
            "  Shell ID: 6501bbd575b961a27df00e30ab48a4fd\n"
            f"  Config path: {guard.CONFIG_PATH}/shell.qml\n"
            "  Display connection: wayland/wayland-2\n"
        )
        calls = []

        def fake_run(cmd, **kwargs):
            calls.append(cmd)
            if cmd[:2] == ["qs", "list"]:
                return subprocess.CompletedProcess(cmd, 0, listing, "")
            return subprocess.CompletedProcess(cmd, 0, "unlocked\n", "")

        with mock.patch.object(guard.subprocess, "run", side_effect=fake_run):
            self.assertEqual(guard.ipc_status(), "unlocked")

        self.assertTrue(
            any("--id" in cmd and "r23gbhn2pt" in cmd for cmd in calls),
            f"expected an instance-id IPC call, got {calls}",
        )


class LockRecoveryTest(unittest.TestCase):
    def run_poll(self, statuses, unlock_on=None, pids=None):
        guard = load_guard()
        guard.log = mock.Mock()
        guard.session_signature = lambda: "test"
        guard.carry_lock_marker = mock.Mock()
        guard.qs_pids = mock.Mock(return_value=[123], side_effect=pids)
        guard.stale_shells = lambda live: []
        guard.stop_shell = mock.Mock()
        guard.start_shell = mock.Mock()
        guard.clear_crashed_lockscreen = mock.Mock()
        guard.wait_for_secure = mock.Mock(return_value=True)
        samples = []
        guard.marker_locked = lambda: unlock_on is None or len(samples) < unlock_on

        def status():
            samples.append(statuses[min(len(samples), len(statuses) - 1)])
            return samples[-1]

        guard.ipc_status = status
        guard.POLL_SECONDS = 2

        def sleep(seconds):
            if seconds >= guard.POLL_SECONDS:
                raise SystemExit

        with mock.patch.object(guard.time, "sleep", sleep), self.assertRaises(SystemExit):
            guard.main()
        self.assertNotIn("guard error", str(guard.log.call_args_list))
        return guard, samples

    def test_unlock_during_either_ipc_probe_cancels_restart(self):
        for probe in (1, 2):
            with self.subTest(probe=probe):
                guard, _ = self.run_poll(["unlocked"], unlock_on=probe)
                guard.stop_shell.assert_not_called()
                guard.start_shell.assert_not_called()
                guard.clear_crashed_lockscreen.assert_not_called()

    def test_transient_status_recovers_without_restart(self):
        for status in ("locked-insecure", "unlocked", None):
            with self.subTest(status=status):
                guard, _ = self.run_poll([status, "locked-secure"])
                guard.stop_shell.assert_not_called()

    def test_persistent_failure_is_confirmed_and_repaired_before_next_poll(self):
        guard, samples = self.run_poll(["locked-insecure"])
        self.assertEqual(samples, ["locked-insecure", "locked-insecure"])
        guard.stop_shell.assert_called_once()
        guard.start_shell.assert_called_once()
        guard.clear_crashed_lockscreen.assert_called_once()

    def test_recovered_shell_is_not_stopped_after_missing_pid(self):
        guard, _ = self.run_poll([None, "locked-secure"], pids=[[], [123]])
        guard.stop_shell.assert_not_called()


if __name__ == "__main__":
    unittest.main()
