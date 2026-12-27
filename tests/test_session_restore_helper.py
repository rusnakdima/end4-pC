#!/usr/bin/env python3
"""Offline tests for the hypr-persist wrapper used by services/SessionRestore.qml.

No Hyprland, Quickshell or AUR install is needed: the wrapper talks to a fake
hypr-persist binary on a temp PATH and reads sessions from a temp directory.
Run with the repository test runner: tests/run-python-tests.sh
"""

import json
import os
import shlex
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
HELPER = REPO / "scripts" / "hypr-session-restore" / "sessionctl.sh"


class SessionCtlTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.sessions = self.root / "sessions"
        self.sessions.mkdir()
        self.config = self.root / "hypr-persist.toml"
        self.env = dict(os.environ)
        self.env["HYPERSIST_SESSION_DIR"] = str(self.sessions)
        self.env["HYPERSIST_CONFIG"] = str(self.config)
        # Never touch the real user manager from unit tests: record the
        # idle-inhibitor plumbing calls instead.
        self.inhibit_log = self.root / "inhibit.log"
        self.env["END4PC_RESTORE_MARKER"] = str(self.root / "restore-active")
        self.env["SYSTEMCTL_BIN"] = str(self._fake_tool("systemctl"))
        self.env["SYSTEMD_RUN_BIN"] = str(self._fake_tool("systemd-run"))
        # Never signal the real session daemon from a unit test.
        self.env["PKILL_BIN"] = str(self._fake_tool("pkill"))
        if not HELPER.exists():
            self.fail("session helper is missing: %s" % HELPER)

    def _fake_tool(self, name):
        path = self.root / name
        path.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s %s\\n' \"" + name + "\" \"$*\" >> "
            + shlex.quote(str(self.inhibit_log)) + "\n"
        )
        path.chmod(0o755)
        return path

    def write_config(self, restore=True):
        self.config.write_text(
            "[general]\n"
            "save_interval = 60\n"
            "restore_on_start = %s\n"
            "settle_delay = 10\n"
            "notify = true\n"
            "\n"
            "[rules]\n"
            'exclude = ["^xdg-desktop-portal.*"]\n'
            % ("true" if restore else "false")
        )

    def run_helper(self, *args, binary=None):
        env = dict(self.env)
        if binary is not None:
            env["HYPERSIST_BIN"] = str(binary)
        return subprocess.run(
            [str(HELPER), *args], env=env, text=True, capture_output=True
        )

    def fake_binary(self):
        """A stand-in for hypr-persist that records each argv line."""
        path = self.root / "hypr-persist"
        log = self.root / "calls.log"
        path.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s\\n' \"$*\" >> " + shlex.quote(str(log)) + "\n"
        )
        path.chmod(0o755)
        return path, log

    def test_status_reports_restore_on_start_true_and_false(self):
        binary, _ = self.fake_binary()
        for value in (True, False):
            self.write_config(value)
            result = self.run_helper("status", binary=binary)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIs(json.loads(result.stdout)["restoreOnStart"], value)

    def test_set_restore_preserves_other_config_keys_and_is_idempotent(self):
        self.write_config(True)
        result = self.run_helper("set-restore", "off")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["restoreOnStart"], False)
        first = self.config.read_text()
        self.assertIn("settle_delay = 10", first)
        self.assertIn("notify = true", first)
        self.assertIn("save_interval = 60", first)
        self.assertIn('exclude = ["^xdg-desktop-portal.*"]', first)
        self.assertIn("restore_on_start = false", first)

        again = self.run_helper("set-restore", "off")
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(self.config.read_text(), first)

    def test_prepare_exit_on_saves_unnamed_session_and_sets_flag(self):
        binary, log = self.fake_binary()
        self.write_config(False)
        result = self.run_helper("prepare-exit", "on", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["restoreOnStart"], True)
        self.assertIs(payload["saved"], True)
        self.assertEqual(log.read_text(), "save\n")
        self.assertIn("restore_on_start = true", self.config.read_text())
        # The daemon's periodic/final save must not overwrite the snapshot.
        self.assertIn("pkill -KILL -x hypr-persist", self.inhibit_log.read_text())

    def test_prepare_exit_off_does_not_call_binary_and_sets_false(self):
        binary, log = self.fake_binary()
        self.write_config(True)
        result = self.run_helper("prepare-exit", "off", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["restoreOnStart"], False)
        self.assertIs(payload["saved"], False)
        self.assertFalse(log.exists(), "unchecked exit must not save")
        self.assertIn("restore_on_start = false", self.config.read_text())
        self.assertFalse(self.inhibit_log.exists(),
                         "unchecked exit must leave the daemon alone")

    def test_prepare_exit_failed_save_leaves_the_daemon_running(self):
        path = self.root / "hypr-persist"
        path.write_text("#!/usr/bin/env bash\nexit 1\n")
        path.chmod(0o755)
        self.write_config(True)
        result = self.run_helper("prepare-exit", "on", binary=path)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["saved"], False)
        # The daemon's own autosave is the only remaining fallback.
        self.assertFalse(self.inhibit_log.exists(),
                         "a failed save must not stop the daemon")

    def test_prepare_exit_on_with_missing_binary_still_succeeds_with_saved_false(self):
        self.write_config(False)
        result = self.run_helper("prepare-exit", "on",
                                 binary=self.root / "does-not-exist")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertIs(payload["saved"], False)
        self.assertIs(payload["restoreOnStart"], True)

    def test_set_restore_reports_a_failed_config_write(self):
        blocked = self.root / "blocked"
        blocked.write_text("not a directory\n")
        env = dict(self.env)
        env["HYPERSIST_CONFIG"] = str(blocked / "config.toml")
        result = subprocess.run(
            [str(HELPER), "set-restore", "off"], env=env,
            text=True, capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIn("config", payload["error"])

    def test_prepare_exit_reports_a_failed_config_write_without_saving(self):
        binary, log = self.fake_binary()
        blocked = self.root / "blocked"
        blocked.write_text("not a directory\n")
        env = dict(self.env)
        env["HYPERSIST_CONFIG"] = str(blocked / "config.toml")
        env["HYPERSIST_BIN"] = str(binary)
        result = subprocess.run(
            [str(HELPER), "prepare-exit", "on"], env=env,
            text=True, capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIs(payload["saved"], False)
        self.assertFalse(log.exists(), "no snapshot after a failed config write")

    def test_list_returns_sorted_toml_names_without_extension(self):
        (self.sessions / "work.toml").write_text("[general]\n")
        (self.sessions / "alpha.toml").write_text("[general]\n")
        (self.sessions / "notes.txt").write_text("not a session\n")

        result = self.run_helper("list")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], True)
        self.assertEqual([s["name"] for s in payload["sessions"]], ["alpha", "work"])

    def test_default_session_dir_is_the_sessions_subdirectory(self):
        # hypr-persist writes to ~/.local/share/hypr-persist/sessions, not to
        # the parent directory. The shell menu must find those files by default.
        env = dict(self.env)
        env.pop("HYPERSIST_SESSION_DIR", None)
        env["HOME"] = str(self.root)
        default_dir = self.root / ".local/share/hypr-persist/sessions"
        default_dir.mkdir(parents=True)
        (default_dir / "work.toml").write_text("[general]\n")

        result = subprocess.run(
            [str(HELPER), "list"], env=env, text=True, capture_output=True
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            [s["name"] for s in json.loads(result.stdout)["sessions"]], ["work"]
        )

    def test_list_of_empty_directory_is_empty(self):
        result = self.run_helper("list")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["sessions"], [])

    def test_status_without_binary_reports_unavailable(self):
        result = self.run_helper("status", binary=self.root / "does-not-exist")
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertIs(payload["available"], False)
        self.assertIn("not installed", payload["error"])

    def test_save_forwards_the_name_to_the_binary(self):
        binary, log = self.fake_binary()
        result = self.run_helper("save", "work", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertEqual((payload["ok"], payload["action"], payload["name"]),
                         (True, "save", "work"))
        self.assertEqual(log.read_text(), "save work\n")

    def test_restore_without_name_restores_the_latest_session(self):
        binary, log = self.fake_binary()
        result = self.run_helper("restore", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["action"], "restore")
        self.assertEqual(log.read_text(), "restore\n")

    def test_delete_without_name_fails_before_calling_the_binary(self):
        binary, log = self.fake_binary()
        result = self.run_helper("delete", binary=binary)
        self.assertNotEqual(result.returncode, 0)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIn("name", payload["error"])
        self.assertFalse(log.exists(), "delete must not reach the binary without a name")


class SessionLayoutRestoreTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.sessions = self.root / "sessions"
        self.sessions.mkdir()
        self.config = self.root / "hypr-persist.toml"
        self.config.write_text("[general]\nrestore_on_start = true\n")
        self.workspaces = self.root / "sessionWorkspaces.lua"
        self.env = dict(os.environ)
        self.env["HYPERSIST_SESSION_DIR"] = str(self.sessions)
        self.env["HYPERSIST_CONFIG"] = str(self.config)
        self.env["HYPRLAND_WORKSPACES_FILE"] = str(self.workspaces)
        self.env["END4PC_RESTORE_MARKER"] = str(self.root / "restore-active")
        # Multi-pass reconcile must not slow the suite down.
        self.env["SESSIONCTL_RECONCILE_DELAY_SEC"] = "0"
        self.inhibit_log = self.root / "inhibit.log"
        self.env["SYSTEMCTL_BIN"] = str(self._fake_tool("systemctl"))
        self.env["SYSTEMD_RUN_BIN"] = str(self._fake_tool("systemd-run"))
        self.env["PKILL_BIN"] = str(self._fake_tool("pkill"))
        # Hermetic process table: the real one has a kitty and a zen running,
        # which would randomly silence the relaunch assertions below.
        self.proc = self.root / "proc"
        self.proc.mkdir()
        self.env["END4PC_PROC_ROOT"] = str(self.proc)
        helper = REPO / "scripts/hypr-session-restore/sessionctl.sh"
        self.helper = helper

    def _fake_tool(self, name):
        path = self.root / name
        path.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s %s\\n' \"" + name + "\" \"$*\" >> "
            + shlex.quote(str(self.inhibit_log)) + "\n"
        )
        path.chmod(0o755)
        return path

    def fake_binary(self, session_text=None):
        path = self.root / "hypr-persist"
        if session_text is None:
            path.write_text("#!/usr/bin/env bash\nexit 0\n")
        else:
            path.write_text(
                "#!/usr/bin/env bash\n"
                "if [[ $1 == save ]]; then\n"
                "  cat > " + shlex.quote(str(self.sessions / "last.toml")) + " <<'TOML'\n"
                + session_text + "TOML\n"
                "fi\n"
            )
        path.chmod(0o755)
        return path

    def fake_hyprctl(self, clients="[]", fail_dispatch=False,
                     monitors='[{"name":"eDP-1"},{"name":"DP-2"}]'):
        path = self.root / "hyprctl"
        log = self.root / "hyprctl.log"
        body = (
            "#!/usr/bin/env bash\n"
            "printf '%s\\n' \"$*\" >> " + shlex.quote(str(log)) + "\n"
            "case \"$*\" in\n"
            "  '-j monitors') printf '%s\\n' " + shlex.quote(monitors) + " ;;\n"
            "  '-j clients') printf '%s\\n' " + shlex.quote(clients) + " ;;\n"
            "  '-j getoption misc:focus_on_activate') "
            "printf '%s\\n' '{\"bool\": true}' ;;\n"
            "  '-j activeworkspace') printf '%s\\n' '{\"name\":\"1\",\"id\":1}' ;;\n"
        )
        if fail_dispatch:
            body += "  'dispatch hl.dsp.workspace.move({ workspace = \"1\", monitor = \"eDP-1\" })') exit 1 ;;\n"
        body += "esac\nexit 0\n"
        path.write_text(body)
        path.chmod(0o755)
        return path, log

    def run_helper(self, *args, binary=None, hyprctl=None):
        env = dict(self.env)
        if binary is not None:
            env["HYPERSIST_BIN"] = str(binary)
        if hyprctl is not None:
            env["HYPRCTL_BIN"] = str(hyprctl)
        return subprocess.run([str(self.helper), *args], env=env,
                              text=True, capture_output=True)

    SESSION = (
        "[[window]]\n"
        'app_id = "kitty"\n'
        'launch_cmd = "kitty"\n'
        'workspace = "1"\n'
        'monitor = "eDP-1"\n'
        "\n"
        "[[window]]\n"
        'app_id = "zen"\n'
        'launch_cmd = "/opt/zen/zen"\n'
        'workspace = "11"\n'
        'monitor = "DP-2"\n'
    )

    def test_prepare_exit_writes_workspace_rules_from_a_fresh_snapshot(self):
        binary = self.fake_binary(self.SESSION)
        hyprctl, _ = self.fake_hyprctl(monitors='[{"name":"eDP-1"}]')
        result = self.run_helper("prepare-exit", "on", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        text = self.workspaces.read_text()
        self.assertIn('hl.workspace_rule({ workspace = "1", monitor = "eDP-1" })', text)
        self.assertNotIn("DP-2", text)

    def test_save_also_writes_workspace_rules(self):
        binary = self.fake_binary(self.SESSION)
        hyprctl, _ = self.fake_hyprctl()
        result = self.run_helper("save", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        text = self.workspaces.read_text()
        self.assertIn('workspace = "1"', text)
        self.assertIn('workspace = "11"', text)

    def test_prepare_exit_off_leaves_workspace_rules_untouched(self):
        self.workspaces.write_text("-- my own tuning\n")
        binary = self.fake_binary()
        hyprctl, _ = self.fake_hyprctl()
        result = self.run_helper("prepare-exit", "off", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.workspaces.read_text(), "-- my own tuning\n")

    ZEN_ONLY = (
        "[[window]]\n"
        'app_id = "zen"\n'
        'launch_cmd = "/opt/zen/zen"\n'
        'workspace = "11"\n'
        'monitor = "DP-2"\n'
    )

    KITTY_CLIENTS = (
        '[{"class":"kitty","fullscreen":1,"floating":false,"at":[10,20],'
        '"size":[800,600],"monitor":0,"workspace":{"name":"2"}}]'
    )

    def test_prepare_exit_injects_open_kitty_back_tiled(self):
        # The daemon never saves kitty (excluded), so prepare-exit records
        # the open terminal itself — fullscreen stripped, or it would
        # reopen maximized over every other restored window.
        self.env["END4PC_TERMINAL_SIDECAR"] = str(self.root / "terminal.toml")
        binary = self.fake_binary(self.ZEN_ONLY)
        hyprctl, _ = self.fake_hyprctl(
            clients=self.KITTY_CLIENTS,
            monitors='[{"id":0,"name":"eDP-1"}]',
        )
        result = self.run_helper("prepare-exit", "on", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        text = (self.sessions / "last.toml").read_text()
        self.assertIn('app_id = "kitty"', text)
        self.assertIn('workspace = "2"', text)
        self.assertIn('monitor = "eDP-1"', text)
        self.assertIn("fullscreen = false", text)
        self.assertNotIn("fullscreen = true", text)
        # The workspace rule for the terminal's workspace is written too.
        rules = self.workspaces.read_text()
        self.assertIn('hl.workspace_rule({ workspace = "2", monitor = "eDP-1" })', rules)
        # The sidecar is refreshed from the live clients too, so a terminal
        # closed before logout is not resurrected from a stale snapshot.
        sidecar = self.root / "terminal.toml"
        self.assertTrue(sidecar.exists())
        self.assertIn('app_id = "kitty"', sidecar.read_text())

    def test_snapshot_terminal_sidecar_reconciled_when_prepare_exit_skipped(self):
        # Shutdown paths that never run prepare-exit (tty, forced reboot)
        # still restore kitty from the periodic sidecar snapshot.
        sidecar = self.root / "terminal.toml"
        self.env["END4PC_TERMINAL_SIDECAR"] = str(sidecar)
        binary = self.fake_binary()
        hyprctl, _ = self.fake_hyprctl(
            clients=self.KITTY_CLIENTS,
            monitors='[{"id":0,"name":"eDP-1"}]',
        )
        result = self.run_helper("snapshot-terminal", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        payload = json.loads(result.stdout)
        self.assertEqual(payload["windows"], 1)
        self.assertTrue(sidecar.exists())
        self.assertIn("fullscreen = false", sidecar.read_text())

        (self.sessions / "last.toml").write_text(self.ZEN_ONLY)
        hyprctl2, log = self.fake_hyprctl(clients="[]")
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl2)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = log.read_text()
        self.assertIn('hl.exec_cmd("kitty", { workspace = "2 silent" })', calls)

    def test_restore_rebinds_and_relaunches_missing_windows_silently(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        clients = '[{"class":"kitty","workspace":{"name":"1"}}]'
        hyprctl, log = self.fake_hyprctl(clients=clients)
        result = self.run_helper("restore", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = log.read_text()
        # Hyprland 0.57 (Lua config) treats `hyprctl keyword` as an unknown
        # request; the working form is hl.config via eval.
        self.assertIn("eval hl.config({ misc = { focus_on_activate = false } })", calls)
        self.assertIn('hl.dsp.workspace.move({ workspace = "1", monitor = "eDP-1" })', calls)
        self.assertIn('hl.exec_cmd("/opt/zen/zen", { workspace = "11 silent" })', calls)
        self.assertTrue(calls.rstrip().endswith(
            "eval hl.config({ misc = { focus_on_activate = true } })"),
            calls)

    def test_reconcile_rebinds_and_relaunches_without_calling_hypr_persist(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        binary_log = self.root / "persist.log"
        binary.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s\\n' \"$*\" >> " + shlex.quote(str(binary_log)) + "\n"
        )
        binary.chmod(0o755)
        clients = '[{"class":"kitty","workspace":{"name":"1"}}]'
        hyprctl, log = self.fake_hyprctl(clients=clients)
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(binary_log.exists(), "reconcile must not restore twice")
        calls = log.read_text()
        self.assertIn('hl.dsp.workspace.move({ workspace = "1", monitor = "eDP-1" })', calls)
        self.assertIn('hl.exec_cmd("/opt/zen/zen", { workspace = "11 silent" })', calls)

    def test_reconcile_launches_single_instance_browser_once(self):
        # zen is single-instance (remote): launching it once per saved
        # window opens a second window in the same browser instead of
        # restoring the second saved window's tabs, so two saved zen
        # windows must still produce exactly one launch. The browser's
        # own session restore brings back its remaining windows.
        (self.sessions / "last.toml").write_text(
            "[[window]]\n"
            'app_id = "zen"\n'
            'launch_cmd = "/opt/zen-browser-bin/zen-bin"\n'
            'workspace = "6"\n'
            'monitor = "eDP-1"\n'
            "\n"
            "[[window]]\n"
            'app_id = "zen"\n'
            'launch_cmd = "/opt/zen-browser-bin/zen-bin"\n'
            'workspace = "11"\n'
            'monitor = "DP-2"\n'
        )
        binary = self.fake_binary()
        hyprctl, log = self.fake_hyprctl(clients="[]")
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = log.read_text()
        self.assertEqual(
            calls.count('hl.exec_cmd("/opt/zen-browser-bin/zen-bin", { workspace = "6 silent" })'),
            1)
        self.assertNotIn('workspace = "11 silent"', calls)

    def test_reconcile_moves_a_misplaced_browser_window_silently(self):
        # A remote launch ignores the silent-workspace exec rule and lands
        # on the running instance's workspace. The saved zen window then
        # exists but on the wrong workspace: move it silently instead of
        # launching the browser again.
        (self.sessions / "last.toml").write_text(
            "[[window]]\n"
            'app_id = "zen"\n'
            'launch_cmd = "/opt/zen-browser-bin/zen-bin"\n'
            'workspace = "6"\n'
            'monitor = "eDP-1"\n'
        )
        entry = self.proc / "100"
        entry.mkdir()
        (entry / "cmdline").write_bytes(b"/opt/zen-browser-bin/zen-bin\0")
        binary = self.fake_binary()
        clients = '[{"class":"zen","address":"0xabc","workspace":{"name":"1"}}]'
        hyprctl, log = self.fake_hyprctl(clients=clients)
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = log.read_text()
        self.assertIn(
            'hl.dsp.window.move({ workspace = "6", follow = false, window = "address:0xabc" })',
            calls)
        self.assertNotIn("hl.exec_cmd", calls,
                         "a live window on the wrong workspace is moved, not relaunched")

    def test_snapshot_terminal_skips_while_restore_in_progress(self):
        sidecar = self.root / "terminal.toml"
        self.env["END4PC_TERMINAL_SIDECAR"] = str(sidecar)
        marker = self.root / "restore-active"
        marker.write_text("")
        binary = self.fake_binary()
        hyprctl, _ = self.fake_hyprctl(
            clients=self.KITTY_CLIENTS,
            monitors='[{"id":0,"name":"eDP-1"}]',
        )
        result = self.run_helper("snapshot-terminal", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["windows"], 0)
        self.assertFalse(sidecar.exists(),
                         "a snapshot during restore must not overwrite the sidecar")
        marker.unlink()
        result = self.run_helper("snapshot-terminal", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["windows"], 1)
        self.assertTrue(sidecar.exists())

    def test_snapshot_terminal_ignores_a_stale_restore_marker(self):
        sidecar = self.root / "terminal.toml"
        self.env["END4PC_TERMINAL_SIDECAR"] = str(sidecar)
        self.env["SESSIONCTL_RESTORE_MARKER_MAX_AGE"] = "1"
        marker = self.root / "restore-active"
        marker.write_text("")
        old = time.time() - 10
        os.utime(marker, (old, old))
        binary = self.fake_binary()
        hyprctl, _ = self.fake_hyprctl(
            clients=self.KITTY_CLIENTS,
            monitors='[{"id":0,"name":"eDP-1"}]',
        )
        result = self.run_helper("snapshot-terminal", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)["windows"], 1)
        self.assertTrue(sidecar.exists())
        self.assertFalse(marker.exists(), "a stale marker must be discarded")

    def test_reconcile_clears_the_restore_marker(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        marker = self.root / "restore-active"
        marker.write_text("")
        binary = self.fake_binary()
        hyprctl, _ = self.fake_hyprctl(clients="[]")
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(marker.exists())

    def test_restore_without_hyprctl_still_succeeds(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        result = self.run_helper("restore", binary=binary,
                                 hyprctl=self.root / "missing-hyprctl")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIs(json.loads(result.stdout)["ok"], True)

    def test_restore_restores_focus_setting_after_a_failed_dispatch(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        hyprctl, log = self.fake_hyprctl(clients="[]", fail_dispatch=True)
        result = self.run_helper("restore", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(log.read_text().rstrip().endswith(
            "eval hl.config({ misc = { focus_on_activate = true } })"))

    def test_restore_holds_and_releases_the_idle_inhibitor(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        hyprctl, _ = self.fake_hyprctl()
        result = self.run_helper("restore", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.inhibit_log.read_text()
        self.assertIn("systemd-run --user --collect --unit=end4pc-restore-inhibit",
                      calls)
        self.assertIn("systemd-inhibit --what=idle", calls)
        # Released after the restore, on the success path.
        self.assertTrue(calls.rstrip().endswith(
            "systemctl --user stop end4pc-restore-inhibit.service"), calls)

    def test_inhibit_start_and_stop_commands(self):
        result = self.run_helper("inhibit-start")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIs(json.loads(result.stdout)["ok"], True)
        # inhibit-start must not release what it just took (no EXIT trap).
        self.assertNotIn("stop end4pc-restore-inhibit", self.inhibit_log.read_text())
        # It also marks a restore as in progress so the shell's periodic
        # snapshot does not overwrite the saved sidecar during login.
        self.assertTrue((self.root / "restore-active").exists())
        result = self.run_helper("inhibit-stop")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("systemctl --user stop end4pc-restore-inhibit.service",
                      self.inhibit_log.read_text())

    def test_start_daemon_kills_stale_daemon_before_execing_binary(self):
        binary = self.root / "hypr-persist"
        log = self.root / "persist-started.log"
        binary.write_text(
            "#!/usr/bin/env bash\n"
            "printf 'started\\n' >> " + shlex.quote(str(log)) + "\n"
        )
        binary.chmod(0o755)
        result = self.run_helper("start-daemon", binary=binary)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("pkill -KILL -x hypr-persist", self.inhibit_log.read_text())
        self.assertTrue(log.exists(), "start-daemon must exec hypr-persist")

    def test_reconcile_waits_for_unlock_before_dispatching(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        hyprctl, log = self.fake_hyprctl(clients="[]")
        marker = self.root / "end4-pC-locked"
        marker.write_text("test-sig\n")
        env = dict(self.env)
        env["HYPRLAND_INSTANCE_SIGNATURE"] = "test-sig"
        env["END4PC_LOCK_MARKER"] = str(marker)
        env["SESSIONCTL_LOCK_WAIT_SEC"] = "10"
        env["SESSIONCTL_LOCK_POLL_SEC"] = "1"
        env["HYPERSIST_BIN"] = str(binary)
        env["HYPRCTL_BIN"] = str(hyprctl)

        def unlock_soon():
            time.sleep(1.5)
            marker.write_text(" \n")

        threading.Thread(target=unlock_soon, daemon=True).start()
        started = time.monotonic()
        result = subprocess.run([str(self.helper), "reconcile"], env=env,
                                text=True, capture_output=True)
        elapsed = time.monotonic() - started
        self.assertEqual(result.returncode, 0, result.stderr)
        # The dispatch must not have happened behind the lock: the helper
        # had to wait for the unlock (~1.5 s) first.
        self.assertGreaterEqual(elapsed, 1.0)
        self.assertIn('hl.dsp.workspace.move({ workspace = "1", monitor = "eDP-1" })', log.read_text())

    def test_reconcile_relaunches_each_missing_window_once_across_passes(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        binary = self.fake_binary()
        hyprctl, log = self.fake_hyprctl(clients="[]")
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = log.read_text()
        # Both windows are missing on every pass (static fake client list),
        # but each may be relaunched only once per reconcile invocation.
        self.assertEqual(calls.count('hl.exec_cmd("kitty", { workspace = "1 silent" })'), 1)
        self.assertEqual(
            calls.count('hl.exec_cmd("/opt/zen/zen", { workspace = "11 silent" })'), 1)

    def test_reconcile_skips_a_window_whose_app_is_already_starting(self):
        # hypr-persist restores windows one by one, waiting up to 15 s for
        # each. Relaunching an app whose process is already alive is what
        # opened apps twice shortly after login.
        (self.sessions / "last.toml").write_text(
            "[[window]]\n"
            'app_id = "zen"\n'
            'launch_cmd = "/opt/zen-browser-bin/zen-bin"\n'
            'workspace = "11"\n'
            'monitor = "DP-2"\n'
            "\n"
            "[[window]]\n"
            'app_id = "foo"\n'
            'launch_cmd = "foo-launcher"\n'
            'workspace = "3"\n'
            'monitor = "eDP-1"\n'
        )
        entry = self.proc / "100"
        entry.mkdir()
        (entry / "cmdline").write_bytes(b"/opt/zen-browser-bin/zen-bin\0")
        binary = self.fake_binary()
        hyprctl, log = self.fake_hyprctl(clients="[]")
        result = self.run_helper("reconcile", binary=binary, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = log.read_text()
        self.assertNotIn("zen-bin", calls,
                         "a starting app must not be launched a second time")
        self.assertIn('hl.exec_cmd("foo-launcher", { workspace = "3 silent" })', calls)

    def test_restore_failure_reports_stderr_and_releases_inhibitor(self):
        (self.sessions / "last.toml").write_text(self.SESSION)
        path = self.root / "hypr-persist"
        path.write_text(
            "#!/usr/bin/env bash\n"
            "echo 'boom: no socket' >&2\n"
            "exit 3\n"
        )
        path.chmod(0o755)
        hyprctl, _ = self.fake_hyprctl()
        result = self.run_helper("restore", binary=path, hyprctl=hyprctl)
        self.assertEqual(result.returncode, 1)
        payload = json.loads(result.stdout)
        self.assertIs(payload["ok"], False)
        self.assertIn("hypr-persist action failed", payload["error"])
        self.assertIn("boom: no socket", payload["error"])
        self.assertIn("systemctl --user stop end4pc-restore-inhibit.service",
                      self.inhibit_log.read_text())


if __name__ == "__main__":
    unittest.main()
