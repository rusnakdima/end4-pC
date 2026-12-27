#!/usr/bin/env python3
"""Session restore wiring: service, exit flow, and absence of bar controls."""

import json
import pathlib
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]

FILES = {
    "config": "modules/common/Config.qml",
    "service": "services/SessionRestore.qml",
    "util": "modules/ii/bar/UtilButtons.qml",
    "tools": "modules/ii/settings/pages/ToolsConfig.qml",
    "quick": "services/SettingsQuickControls.qml",
    "catalog": "services/SettingsOptionCatalogData.qml",
    "system_config": "defaults/system-config.json",
    "locale": "translations/en_US.json",
    "shell": "shell.qml",
    "waffle_bar": "modules/waffle/bar/WaffleBarContent.qml",
    "shell_harness": "tests/shell-tests/shell.qml",
    "install": "install.sh",
    "sync": "sync.sh",
    "session_fn": "modules/common/functions/Session.qml",
    "ii_session": "modules/ii/sessionScreen/SessionScreen.qml",
}


class SessionRestoreWiringTests(unittest.TestCase):
    def setUp(self):
        self.text = {}
        for name, rel in FILES.items():
            path = REPO / rel
            if not path.exists():
                self.fail("session restore wiring is missing: %s" % rel)
            self.text[name] = path.read_text(encoding="utf-8")

    def test_service_exposes_the_ipc_target_and_helper(self):
        service = self.text["service"]
        self.assertIn("pragma Singleton", service)
        self.assertIn('target: "sessionRestore"', service)
        self.assertIn("sessionctl.sh", service)
        for action in ("list", "status", "save", "restore", "delete"):
            self.assertIn('"%s"' % action, service)
        self.assertIn("function refresh(): string", service)

    def test_service_exposes_restore_flag_and_exit_prepare(self):
        service = self.text["service"]
        self.assertIn("property bool restoreOnStart", service)
        self.assertIn("function setRestoreOnStart(value: bool): void", service)
        self.assertIn("function prepareExit(enabled: bool, callback: var): void", service)
        self.assertIn("set-restore", service)
        self.assertIn("prepare-exit", service)

    def test_exit_actions_save_before_closing_windows(self):
        session_fn = self.text["session_fn"]
        call = "SessionRestore.prepareExit(SessionRestore.restoreOnStart,"
        self.assertIn(call, session_fn)
        for action in ("poweroff", "reboot", "logout", "rebootToFirmware"):
            self.assertIn("function %s()" % action, session_fn)
        # Every window kill must happen inside the deferred callback, never
        # before the snapshot is written.
        self.assertLess(session_fn.index("function prepareExit("),
                        session_fn.index("            closeAllWindows();"))
        self.assertGreaterEqual(session_fn.count("closeAllWindows()"), 4)

    def test_busy_checkbox_write_defers_a_real_prepare_exit(self):
        service = self.text["service"]
        self.assertIn("property bool pendingPrepareExit", service)
        self.assertIn("property bool pendingPrepareExitEnabled", service)
        self.assertIn("function startPrepareExit(enabled: bool): void", service)
        prepare = service[service.index("function prepareExit("):]
        prepare = prepare[:prepare.index("function notify(")]
        self.assertIn("if (root.busy) {", prepare)
        self.assertIn("root.pendingPrepareExit = true;", prepare)
        self.assertIn("root.pendingPrepareExitEnabled = enabled;", prepare)
        # The queued prepare must actually run `prepare-exit` before the
        # exit callback is released; borrowing the set-restore completion
        # would skip the snapshot.
        self.assertLess(service.index("if (root.pendingPrepareExit) {"),
                        service.rindex("root.finishExit()"))
        self.assertIn("root.startPrepareExit(root.pendingPrepareExitEnabled);",
                      service)

    def test_restore_while_locked_is_deferred_until_unlock(self):
        service = self.text["service"]
        self.assertIn("property bool pendingRestore", service)
        self.assertIn("property string pendingRestoreName", service)
        # The lock check must queue the request before any helper run.
        restore = service[service.index("function restore(name)"):
                          service.index("function remove(")]
        self.assertIn("GlobalStates.screenLocked", restore)
        self.assertIn("root.pendingRestore = true;", restore)
        self.assertLess(restore.index("GlobalStates.screenLocked"),
                        restore.index("root.runAction"))
        self.assertIn("onScreenLockedChanged", service)
        self.assertIn('Translation.tr("Session restore will run after unlock")',
                      service)
        self.assertIn(
            "Session restore will run after unlock",
            json.loads(self.text["locale"]))

    def test_ii_session_screen_has_restore_checkbox(self):
        screen = self.text["ii_session"]
        for needle in ("check_box", "check_box_outline_blank",
                       'Translation.tr("Reopen windows at next login")',
                       "SessionRestore.setRestoreOnStart(!SessionRestore.restoreOnStart)",
                       "SessionRestore.available && !SessionRestore.busy"):
            self.assertIn(needle, screen)

    def test_no_bar_controls_or_settings_option_remain(self):
        for name in ("util", "waffle_bar", "tools", "quick", "catalog",
                     "system_config", "config", "shell_harness"):
            for needle in ("SessionRestoreButton", "SessionRestoreMenu",
                           "showSessionRestore", "tst_session_restore_button"):
                self.assertNotIn(needle, self.text[name], "%s still has %s" % (name, needle))
        for rel in ("modules/ii/bar/SessionRestoreButton.qml",
                    "modules/ii/bar/SessionRestoreMenu.qml",
                    "modules/waffle/bar/SessionRestoreButton.qml",
                    "tests/shell-tests/tst_session_restore_button.qml"):
            self.assertFalse((REPO / rel).exists(), "%s still exists" % rel)

    def test_ipc_target_is_registered_at_shell_start(self):
        shell = self.text["shell"]
        start = shell.index("id: lateInitTimer")
        end = shell.index("// Panel families")
        self.assertIn("SessionRestore.refresh()", shell[start:end])

    def test_successful_status_clears_a_stale_error(self):
        service = self.text["service"]
        self.assertIn('root.error = d.error || ""', service)

    def test_both_installers_use_the_shared_deploy_helper(self):
        helper = "scripts/hypr-session-restore/deploy.sh"
        self.assertIn(helper, self.text["install"])
        self.assertIn(helper, self.text["sync"])
        self.assertIn("SESSION_RESTORE", self.text["sync"])

    def test_english_string_exists(self):
        strings = json.loads(self.text["locale"])
        self.assertIn("Session restore", strings)


class WorkspacePatchTests(unittest.TestCase):
    def load_patch(self):
        import importlib.util
        path = REPO / "scripts/hyprland/patch-session-workspaces.py"
        spec = importlib.util.spec_from_file_location("patch_session_workspaces", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_patch_adds_managed_require_and_is_idempotent(self):
        patch = self.load_patch().patch
        original = '-- user config\nrequire("custom.general")\n'
        patched, count = patch(original)
        self.assertEqual(count, 1)
        self.assertIn("sessionWorkspaces", patched)
        self.assertIn('require("custom.general")', patched)
        again, count_again = patch(patched)
        self.assertEqual(count_again, 0)
        self.assertEqual(again, patched)

    def load_restore_patch(self):
        import importlib.util
        path = REPO / "scripts/hyprland/patch-session-restore.py"
        spec = importlib.util.spec_from_file_location("patch_session_restore", path)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module

    def test_start_handler_schedules_a_login_reconcile(self):
        patch = self.load_restore_patch().patch
        text, count = patch("-- user\n")
        self.assertEqual(count, 1)
        # Not hl.timer: Hyprland 0.57 cancels Lua timers on config reload.
        self.assertNotIn("hl.timer", text)
        self.assertIn("sleep 4 && bash", text)
        self.assertIn("sessionctl.sh reconcile", text)
        # The idle inhibitor is taken before the daemon starts restoring.
        self.assertIn("sessionctl.sh inhibit-start", text)
        self.assertLess(text.index("sessionctl.sh inhibit-start"),
                        text.index("sessionctl.sh start-daemon"))

    def test_existing_start_handler_is_upgraded_to_schedule_reconcile(self):
        patch = self.load_restore_patch().patch
        old = (patch("-- user\n")[0]
               .replace("sessionctl.sh reconcile", "sessionctl.sh old")
               .replace("sleep 4 && bash", "hl.oldtimer(function()"))
        upgraded, count = patch(old)
        self.assertEqual(count, 1)
        self.assertIn("sleep 4 && bash", upgraded)
        self.assertNotIn("hl.oldtimer", upgraded)

    def test_sync_passes_dry_run_only_when_requested(self):
        sync = (REPO / "sync.sh").read_text()
        self.assertIn('dry_args=(--dry-run)', sync)
        self.assertNotIn('${dry_run:+--dry-run}', sync)

    def test_deploy_wires_the_workspace_patch(self):
        deploy = (REPO / "scripts/hypr-session-restore/deploy.sh").read_text()
        self.assertIn("patch-session-workspaces.py", deploy)


if __name__ == "__main__":
    unittest.main()
