# User files and migrations in `sync.sh`

`sync.sh` no longer guesses which live files are "user edits". It used to treat
any file that differed from the checkout and had changed since the last manifest
as user-owned, which captured generated files (`custom/keybinds.lua`), Python
caches (`__pycache__/*.pyc`) and runtime output (`state/generated-commands.json`)
and restored stale copies over fresh ones.

## Declared user files

`defaults/sync/user-files.json` is the only registry:

```json
{
  "version": 1,
  "user_files": [
    "hypr/custom/keybind-overlay.json",
    "hypr/hypr-persist.toml",
    "config/illogical-impulse/user-overrides.json"
  ]
}
```

- `quickshell/…` and `hypr/…` entries that also exist in the checkout can be
  saved to `.sync/user/` and restored after a deploy, like before.
- Live-only files (the keybind overlay, `hypr-persist.toml`, and
  `user-overrides.json` under `~/.config/illogical-impulse`) are never deployed
  over, so they need no layer copy — they simply stay where they are.
- Everything else — generated Lua, `state/`, `__pycache__/`, caches, system
  defaults and `sync.sh` itself — is never saved to the user layer. Stale
  entries from older sync versions are removed on the next run.

`hypr-persist.toml` is also excluded from the drift check: it is live-only by
design and should not make `sync.sh` report the Hyprland tree as out of sync.

## Running as root: target detection and file ownership

`sync.sh`/`install.sh` run as root without `SUDO_USER` used to pick the first
user directory under `/home` alphabetically, which could deploy into a
stranger's home (the real user's configs then look "dropped") or nowhere.
They now prefer the sole candidate that already owns a deployed config tree
and refuse to guess when the choice is ambiguous — pass `--user NAME` /
`--target-user NAME`, set `SUDO_USER`, or set `SYNC_TARGET_HOME`. A
`SYNC_HOME_ROOT`/`INSTALL_HOME_ROOT` override exists for tests.

A root-started deploy also left root-owned files in the target home (rsync
temp files, `cp -p` restores, generated Lua), after which the shell could no
longer write its own config and settings appeared to revert. Both scripts
now hand the deployed trees back to the target user (`chown -R`) before
finishing; the `user-overrides.json` guard-restore does the same for the
single restored file.

## Versioned migrations

When a change requires updating user-owned config (a new setting, a changed
overlay format), bump `version` in the registry and add
`scripts/migrations/vN.sh`. On the next sync:

1. `sync.sh` reads the applied version from
   `~/.config/quickshell/end4-pC/.sync/user-version`.
2. For every version after it, `scripts/migrations/vN.sh` runs **once**, with
   `END4PC_HOME`, `END4PC_SYNC_STATE` and `END4PC_USER_LAYER` in the environment.
3. The new version is recorded only if every migration succeeded.

Migration v1 removes the false-positive generated/cache entries left by older
sync versions. No user setting is rewritten by it.

## Tests

```bash
python3 -m unittest tests.test_sync_user_registry tests.test_sync_config_layers -v
bash tests/run-python-tests.sh
```

`tests/test_sync_user_registry.py` runs the real `sync.sh` in a temporary
checkout and HOME to prove that generated files are not saved, declared user
files survive, and a bumped version runs its migration exactly once.
