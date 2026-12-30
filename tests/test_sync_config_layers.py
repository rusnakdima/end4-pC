#!/usr/bin/env python3
"""sync.sh and install.sh must keep system defaults and user choices separate."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]

# Files the fake checkout needs so sync.sh can finish cleanly without any
# installer/network side effects. Keybind generation only reads these.
SYNC_HELPER_FILES = (
    "defaults/hyprland/keybinds.json",
    "scripts/hyprland/generate_keybinds.py",
    "systemd/user/end4pc-keep-awake.service",
    "systemd/user/end4pc-lock-guard.service",
    "scripts/lock/end4pc-lock-guard",
    "scripts/hyprland/deploy-session-env.sh",
    "scripts/hyprland/patch-session-env.py",
    "scripts/hyprland/patch-pip-size.py",
)


class SyncConfigLayerTests(unittest.TestCase):
    def setUp(self):
        self.sync = (REPO / "sync.sh").read_text()
        self.install = (REPO / "install.sh").read_text()

    def test_defaults_json_is_exempt_from_user_edit_layer(self):
        self.assertIn('[[ "$rel" == defaults/* ]]', self.sync)
        self.assertIn('user-overrides.json', self.sync)
        self.assertIn('--user-config', self.sync)

    def test_install_seeds_and_verifies_user_config(self):
        self.assertIn('user-overrides.json', self.install)
        self.assertIn('user-overrides.json exists', self.install)
        start = self.install.index("install_ii_config()")
        body = self.install[start:self.install.index("\n}\n", start)]
        # Fresh install: the wallpaper becomes a user-layer value, because
        # the layered shell ignores the legacy config.json seed.
        self.assertIn('default_wallpaper', body)
        self.assertIn('"wallpaperPath"', body)
        # Upgrade: an existing config.json is migrated once instead of being
        # dropped or overwritten.
        self.assertIn('if [[ $had_legacy -eq 1 ]]', body)
        self.assertIn('json.dump(diff(', body)
        # An existing user file is never replaced.
        self.assertIn('if [[ ! -f "$overrides" ]]', body)

    def test_sync_snapshots_and_restores_the_user_file(self):
        # A deploy step that writes the user file must not win: sync keeps a
        # pre-deploy copy and puts it back before migrations run.
        self.assertIn("user-config.sync-backup", self.sync)
        self.assertIn("user_config_file", self.sync)
        self.assertIn("cmp -s \"$user_config_backup\" \"$user_config_file\"", self.sync)
        self.assertIn("restoring the saved copy", self.sync)

    def test_sync_preserves_user_value_and_deploys_new_system_default(self):
        """Run the real sync.sh against a temp HOME/checkout, not the live tree."""
        with tempfile.TemporaryDirectory(prefix="end4pc-sync-test-") as tmp:
            base = Path(tmp)
            checkout = base / "checkout"
            home = base / "home"
            qs_dir = home / ".config/quickshell/end4-pC"
            for path in (checkout / "defaults", qs_dir / "defaults",
                         qs_dir / ".sync/user/quickshell/defaults",
                         home / ".config/hypr", home / ".config/illogical-impulse"):
                path.mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / "sync.sh", checkout / "sync.sh")
            for rel in SYNC_HELPER_FILES:
                dest = checkout / rel
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(REPO / rel, dest)

            system_tree = {"search": {"prefix": {"clipboard": ";"}},
                           "newDefault": "from-checkout"}
            system_json = json.dumps(system_tree, indent=2) + "\n"
            (checkout / "defaults/system-config.json").write_text(system_json)
            # A stale user-layer copy of system defaults must never win after
            # the fresh checkout defaults are deployed.
            (qs_dir / ".sync/user/quickshell/defaults/system-config.json").write_text(
                '{"staleLayer": true}')
            (qs_dir / "defaults/system-config.json").write_text('{"stale": true}')

            user_file = home / ".config/illogical-impulse/user-overrides.json"
            user_tree = {
                "search": {"prefix": {"clipboard": "USER-VALUE"}},
                # App window rules are the reported regression: they are a
                # list<var> in the user layer and must survive sync verbatim.
                "hyprland": {"windowMode": {"appRules": [{
                    "class": "zen",
                    "title": "Picture-in-Picture",
                    "mode": "stacking",
                    "disableOpacity": True,
                    "pin": False,
                    "enabled": True,
                }]}},
            }
            user_text = json.dumps(user_tree, indent=2) + "\n"
            user_file.write_text(user_text)

            env = dict(os.environ)
            env.update(HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"),
                       XDG_RUNTIME_DIR=str(base / "runtime"), SUDO_USER="",
                       # sync.sh runs as root in some test environments. Without
                       # this override it ignores the temp HOME and picks the
                       # first /home user, destroying the live config.
                       SYNC_TARGET_HOME=str(home),
                       SYNC_TARGET_USER=str(os.getuid()))
            proc = subprocess.run(
                ["bash", str(checkout / "sync.sh"), "--no-reload",
                 "--no-audio-restart", "--force", "--no-session-restore"],
                env=env, capture_output=True, text=True, timeout=120)

            self.assertEqual(proc.returncode, 0,
                             "sync.sh failed:\n" + proc.stdout + "\n" + proc.stderr)
            self.assertEqual(user_file.read_text(), user_text,
                             "sync must never overwrite the user's override file")
            self.assertEqual(json.loads(user_file.read_text())["search"]["prefix"]["clipboard"],
                             "USER-VALUE")
            rules = json.loads(user_file.read_text())["hyprland"]["windowMode"]["appRules"]
            self.assertEqual(rules, user_tree["hyprland"]["windowMode"]["appRules"],
                             "app window rules must survive sync unchanged")
            live_system = (qs_dir / "defaults/system-config.json").read_text()
            self.assertEqual(live_system, system_json,
                             "live system defaults must match the checkout")
            live_tree = json.loads(live_system)
            self.assertEqual(live_tree["newDefault"], "from-checkout")
            self.assertNotIn("staleLayer", live_tree,
                             "a stale .sync/user defaults copy must be ignored")


if __name__ == "__main__":
    unittest.main()
