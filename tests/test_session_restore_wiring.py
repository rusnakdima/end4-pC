#!/usr/bin/env python3
"""Session restore must be wired through config, service, bar and settings."""

import json
import pathlib
import unittest

REPO = pathlib.Path(__file__).resolve().parents[1]

FILES = {
    "config": "modules/common/Config.qml",
    "service": "services/SessionRestore.qml",
    "bar": "modules/ii/bar/SessionRestoreButton.qml",
    "menu": "modules/ii/bar/SessionRestoreMenu.qml",
    "util": "modules/ii/bar/UtilButtons.qml",
    "tools": "modules/ii/settings/pages/ToolsConfig.qml",
    "quick": "services/SettingsQuickControls.qml",
    "locale": "translations/en_US.json",
    "shell": "shell.qml",
    "waffle_button": "modules/waffle/bar/SessionRestoreButton.qml",
    "waffle_bar": "modules/waffle/bar/WaffleBarContent.qml",
    "install": "install.sh",
    "sync": "sync.sh",
}


class SessionRestoreWiringTests(unittest.TestCase):
    def setUp(self):
        self.text = {}
        for name, rel in FILES.items():
            path = REPO / rel
            if not path.exists():
                self.fail("session restore wiring is missing: %s" % rel)
            self.text[name] = path.read_text(encoding="utf-8")

    def test_config_shows_the_button_in_the_util_group_by_default(self):
        self.assertIn("property bool showSessionRestore: true", self.text["config"])

    def test_service_exposes_the_ipc_target_and_helper(self):
        service = self.text["service"]
        self.assertIn("pragma Singleton", service)
        self.assertIn('target: "sessionRestore"', service)
        self.assertIn("sessionctl.sh", service)
        for action in ("list", "status", "save", "restore", "delete"):
            self.assertIn('"%s"' % action, service)
        self.assertIn("function refresh(): string", service)

    def test_bar_widget_uses_the_themed_button_and_popup(self):
        bar = self.text["bar"]
        self.assertIn("UtilButton", bar)
        self.assertIn("SessionRestoreMenu", bar)
        menu = self.text["menu"]
        self.assertIn("PopupWindow", menu)
        self.assertIn("RippleButton", menu)
        self.assertIn("SessionRestore.", menu)

    def test_util_buttons_loads_it_behind_the_config_option(self):
        util = self.text["util"]
        self.assertIn("showSessionRestore", util)
        self.assertIn("SessionRestoreButton", util)
        # A singleton cannot be instantiated with `{}` — that was the bug that
        # made the ii button invisible while the service IPC still worked.
        self.assertNotIn("sourceComponent: SessionRestore {}", util)

    def test_settings_can_toggle_the_button(self):
        self.assertIn("showSessionRestore", self.text["tools"])
        self.assertIn('"tools:Session restore"', self.text["quick"])

    def test_ipc_target_is_registered_at_shell_start(self):
        shell = self.text["shell"]
        start = shell.index("id: lateInitTimer")
        end = shell.index("// Panel families")
        self.assertIn("SessionRestore.refresh()", shell[start:end])

    def test_material_button_follows_the_sibling_util_button_hover_size(self):
        # Session restore sits in the same util row as plain UtilButtons. It
        # must expand on hover like they do, not stay pinned at 26 px.
        bar = self.text["bar"]
        self.assertIn("readonly property Item activeButton", bar)
        self.assertIn("implicitWidth: root.activeButton?.implicitWidth", bar)
        self.assertIn("implicitHeight: root.activeButton?.implicitHeight", bar)
        self.assertNotIn("implicitWidth: 26", bar)
        self.assertIn("forceHovered: menuLoader.active", bar)

    def test_session_restore_is_hidden_on_non_hyprland_compositors(self):
        util = self.text["util"]
        waffle_bar = self.text["waffle_bar"]
        self.assertIn('WM.compositor === "hyprland"', util)
        self.assertIn('WM.compositor === "hyprland"', waffle_bar)

    def test_unavailable_backend_hides_save_controls(self):
        menu = self.text["menu"]
        self.assertIn("visible: SessionRestore.available", menu)
        self.assertIn("enabled: !SessionRestore.busy", menu)

    def test_successful_status_clears_a_stale_error(self):
        service = self.text["service"]
        self.assertIn('root.error = d.error || ""', service)

    def test_waffle_bar_has_a_gated_session_restore_button(self):
        button = self.text["waffle_button"]
        self.assertIn("BarIconButton", button)
        self.assertIn("BarMenu", button)
        self.assertIn("SessionRestore.", button)
        bar = self.text["waffle_bar"]
        self.assertIn("SessionRestoreButton", bar)
        self.assertIn("showSessionRestore", bar)

    def test_both_installers_use_the_shared_deploy_helper(self):
        helper = "scripts/hypr-session-restore/deploy.sh"
        self.assertIn(helper, self.text["install"])
        self.assertIn(helper, self.text["sync"])
        self.assertIn("SESSION_RESTORE", self.text["sync"])

    def test_english_strings_exist(self):
        strings = json.loads(self.text["locale"])
        for key in ("Session restore", "Save session", "Restore session"):
            self.assertIn(key, strings)


if __name__ == "__main__":
    unittest.main()
