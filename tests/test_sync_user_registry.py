#!/usr/bin/env python3
"""sync.sh must use an explicit user-file registry and versioned migrations."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]

SYNC_HELPER_FILES = (
    "defaults/hyprland/keybinds.json",
    "scripts/hyprland/generate_keybinds.py",
    "systemd/user/end4pc-keep-awake.service",
    "systemd/user/end4pc-lock-guard.service",
    "scripts/lock/end4pc-lock-guard",
    "scripts/hyprland/deploy-session-env.sh",
    "scripts/hyprland/patch-session-env.py",
)

REGISTRY = {
    "version": 1,
    "user_files": [
        "hypr/custom/keybind-overlay.json",
        "hypr/hypr-persist.toml",
        "config/illogical-impulse/user-overrides.json",
    ],
}


class SyncUserRegistryTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="end4pc-user-registry-")
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.checkout = self.base / "checkout"
        self.home = self.base / "home"
        self.qs = self.home / ".config/quickshell/end4-pC"
        self.hypr = self.home / ".config/hypr"
        self.sync_dir = self.qs / ".sync"
        self.user_layer = self.sync_dir / "user"
        for path in (self.checkout / "defaults/sync", self.qs / "defaults",
                     self.qs / "defaults/__pycache__", self.qs / "scripts/hyprland/__pycache__",
                     self.qs / "state",
                     self.user_layer / "quickshell/defaults/__pycache__",
                     self.user_layer / "quickshell/scripts/hyprland/__pycache__",
                     self.user_layer / "quickshell/state",
                     self.user_layer / "hypr/custom", self.hypr / "custom",
                     self.home / ".config/illogical-impulse"):
            path.mkdir(parents=True, exist_ok=True)
        shutil.copy(REPO / "sync.sh", self.checkout / "sync.sh")
        for rel in SYNC_HELPER_FILES:
            dest = self.checkout / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(REPO / rel, dest)
        self.registry = self.checkout / "defaults/sync/user-files.json"
        self.write_registry(REGISTRY)

    def write_registry(self, data):
        self.registry.write_text(json.dumps(data, indent=2) + "\n")

    def run_sync(self):
        env = dict(os.environ)
        env.update(HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / ".config"),
                   XDG_RUNTIME_DIR=str(self.base / "runtime"), SUDO_USER="",
                   SYNC_TARGET_HOME=str(self.home), SYNC_TARGET_USER=str(os.getuid()))
        return subprocess.run(
            ["bash", str(self.checkout / "sync.sh"), "--no-reload",
             "--no-audio-restart", "--force", "--no-session-restore"],
            env=env, capture_output=True, text=True, timeout=120,
        )

    def test_generated_and_cache_files_are_removed_from_the_user_layer(self):
        stale = [
            self.user_layer / "quickshell/defaults/__pycache__/x.pyc",
            self.user_layer / "quickshell/scripts/hyprland/__pycache__/y.pyc",
            self.user_layer / "quickshell/state/generated-commands.json",
            self.user_layer / "hypr/custom/keybinds.lua",
        ]
        for path in stale:
            path.write_text("stale\n")
        for live in (self.qs / "defaults/__pycache__/x.pyc",
                     self.qs / "scripts/hyprland/__pycache__/y.pyc",
                     self.qs / "state/generated-commands.json"):
            live.write_text("cache\n")

        proc = self.run_sync()
        self.assertEqual(proc.returncode, 0, proc.stdout + "\n" + proc.stderr)
        for path in stale:
            self.assertFalse(path.exists(), "stale generated file survived: %s" % path)
        self.assertEqual((self.qs / "defaults/__pycache__/x.pyc").read_text(), "cache\n",
                         "live cache file must not be deleted")

    def test_declared_user_files_survive_and_are_not_copied_into_the_layer(self):
        user_file = self.home / ".config/illogical-impulse/user-overrides.json"
        overlay = self.hypr / "custom/keybind-overlay.json"
        persist = self.hypr / "hypr-persist.toml"
        user_file.write_text('{"search": {"prefix": "USER-VALUE"}}\n')
        overlay.write_text('{"overrides": {}}\n')
        persist.write_text("[general]\nrestore_on_start = true\n")

        proc = self.run_sync()
        self.assertEqual(proc.returncode, 0, proc.stdout + "\n" + proc.stderr)
        self.assertEqual(user_file.read_text(), '{"search": {"prefix": "USER-VALUE"}}\n')
        self.assertEqual(overlay.read_text(), '{"overrides": {}}\n')
        self.assertEqual(persist.read_text(), "[general]\nrestore_on_start = true\n")
        self.assertFalse((self.user_layer / "hypr/custom/keybind-overlay.json").exists())
        self.assertFalse((self.user_layer / "hypr/hypr-persist.toml").exists())

    def test_undeclared_live_edits_are_backed_up_before_overwrite(self):
        # Only declared files are auto-restored, but no user content may be
        # lost: a live-only file (rsync --delete would remove it) and a hand
        # edit to a project file must both land in a timestamped backup
        # before the deploy overwrites them.
        live_only = self.qs / "my-user-note.txt"
        live_only.write_text("keep me\n")
        edited_rel = "systemd/user/end4pc-lock-guard.service"
        edited = self.qs / edited_rel
        edited.parent.mkdir(parents=True, exist_ok=True)
        edited.write_text("USER EDIT\n")

        proc = self.run_sync()
        self.assertEqual(proc.returncode, 0, proc.stdout + "\n" + proc.stderr)

        backup_roots = sorted((self.sync_dir / "backups").glob("*/quickshell"))
        self.assertTrue(backup_roots, "no safety backup was written to .sync/backups/")
        saved = {str(p.relative_to(root)) for root in backup_roots for p in root.rglob("*") if p.is_file()}
        self.assertIn("my-user-note.txt", saved)
        self.assertIn(edited_rel, saved)
        self.assertEqual((backup_roots[0] / edited_rel).read_text(), "USER EDIT\n")
        self.assertIn("saved 2 overwritten/deleted live file(s)", proc.stdout)

        # The deploy still lands the project version in the live tree; the
        # live-only file is gone from the tree but survives in the backup.
        self.assertEqual(edited.read_text(), (self.checkout / edited_rel).read_text())
        self.assertFalse(live_only.exists())

    def test_migration_runs_once_and_records_the_registry_version(self):
        data = dict(REGISTRY)
        data["version"] = 2
        self.write_registry(data)
        migrations = self.checkout / "scripts/migrations"
        migrations.mkdir(parents=True, exist_ok=True)
        log = self.base / "migration.log"
        (migrations / "v2.sh").write_text(
            "#!/usr/bin/env bash\n"
            "printf 'v2\\n' >> " + str(log) + "\n"
        )
        (migrations / "v2.sh").chmod(0o755)

        first = self.run_sync()
        self.assertEqual(first.returncode, 0, first.stdout + "\n" + first.stderr)
        second = self.run_sync()
        self.assertEqual(second.returncode, 0, second.stdout + "\n" + second.stderr)
        self.assertEqual(log.read_text(), "v2\n", "a migration must run once")
        self.assertEqual((self.sync_dir / "user-version").read_text().strip(), "2")

    def test_sync_script_declares_registry_and_migration_gate(self):
        sync = (REPO / "sync.sh").read_text()
        for needle in ("user-files.json", "user-version", "run_user_migrations"):
            self.assertIn(needle, sync)

    def test_sdd_workspace_is_not_copied_to_the_live_tree(self):
        sync = (REPO / "sync.sh").read_text()
        self.assertIn("--exclude='/.superpowers/'", sync)
        self.assertIn("--exclude=.superpowers", sync)

    @unittest.skipUnless(os.geteuid() == 0, "root target detection only applies as root")
    def test_root_sync_targets_the_home_that_owns_the_deploy(self):
        # As root without SUDO_USER, sync must never guess "the first user
        # under /home": deploying into the wrong home looks exactly like the
        # real user's configs were dropped.
        homes = self.base / "homes"
        for name in ("alice", "bob"):
            (homes / name).mkdir(parents=True)
        (homes / "bob/.config/quickshell/end4-pC").mkdir(parents=True)
        (homes / "bob/.config/hypr").mkdir(parents=True)
        env = dict(os.environ)
        env.pop("SYNC_TARGET_HOME", None)
        env.pop("SUDO_USER", None)
        env["SYNC_HOME_ROOT"] = str(homes)
        env["HOME"] = str(self.home)
        args = ["bash", str(self.checkout / "sync.sh"), "--dry-run",
                "--no-reload", "--no-audio-restart", "--force",
                "--no-session-restore"]

        proc = subprocess.run(args, env=env, capture_output=True, text=True,
                              timeout=120)
        self.assertIn("target: bob (%s/bob)" % homes, proc.stdout)
        self.assertNotIn("target: alice", proc.stdout)

        # Two deploy owners: refuse instead of picking one arbitrarily.
        (homes / "alice/.config/quickshell/end4-pC").mkdir(parents=True)
        proc = subprocess.run(args, env=env, capture_output=True, text=True,
                              timeout=120)
        self.assertEqual(proc.returncode, 2, proc.stdout + "\n" + proc.stderr)
        self.assertIn("SYNC_TARGET_HOME", proc.stderr)

    def test_live_only_persist_config_is_not_a_drift_error(self):
        sync = (REPO / "sync.sh").read_text()
        self.assertIn("--exclude=hypr-persist.toml", sync)


if __name__ == "__main__":
    unittest.main()
