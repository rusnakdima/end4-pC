# ADR: User config persistence outranks system defaults

- Status: Accepted
- Date: 2026-12-07
- Supersedes: none
- Related: `docs/superpowers/specs/2026-12-03-layered-config-system-design.md`

## Context

The layered config already stores every settings change in
`~/.config/illogical-impulse/user-overrides.json` and merges it over
`defaults/system-config.json`. `sync.sh` copies only the checkout, so the user
file is not part of the deploy.

Two defects still let user choices (most visibly the per-app window rules in
Settings → Hyprland → Layout) disappear:

1. **The hosted test suite wrote the live file.** `Config.filePath` was a dead
   property: `tst_config.qml` and `tst_navigation_rail.qml` "redirected" it,
   but the `FileView`s never read it. Twelve test files mutate
   `Config.options.*`; the debounced writer then persisted those fixtures into
   the real user file. `tst_app_window_rules.qml` leaves
   `{"class":"legacy"}` when the process exits before the restore debounce
   fires. The live file contained exactly that fixture, replacing the user's
   `zen` PiP and `kz-asdc…` rules.
2. **A half-loaded adapter could erase the file.** On startup or a hot reload,
   the adapter briefly holds system defaults before the user layer is applied.
   `writeUserOverrides()` diffed that state against the system tree and wrote
   the resulting empty diff over the user file.
3. **The system snapshot was incomplete.** `generate-system-config.py` only
   parsed single-line values, so the multi-line list defaults
   (`ai.extraModels`, `dock.pinnedApps`, the quick-toggle list) were missing.
   The typed QML defaults then looked like user choices on the first diff and
   were copied into the user file, shadowing future system updates.
4. **The merged mirror carried internal markers.** `merged.json`/`config.json`
   were written from the raw system tree, so scripts read
   `screenRecord.savePath = "@runtime:Directories.videos"` instead of the
   resolved path.
5. **The installer seeded the wrong file.** It wrote the default wallpaper and
   palette seed into `config.json`, which the layered shell no longer reads,
   then created an empty `user-overrides.json`; a fresh install therefore had
   no wallpaper and an upgrade could miss the legacy choices.
6. **Dynamic keybind maps were dropped on load.** `keybinds.overrides` and
   `keybinds.seriesOverrides` are `property var` maps; `applyValues()` merged
   them key by key, and a new key has no leaf in the typed adapter, so every
   override from the user file disappeared. This is why a Super+I override
   lived in the file and in the generated Lua but not in the Settings model.

## Decision

- The hosted suite runs against a disposable `END4PC_CONFIG_ROOT` created by
  `tests/run-shell-tests.sh`. The harness refuses to start without one, so a
  raw `qs -p tests/shell-tests` cannot write the live config.
- `Config.writeUserOverrides()` only runs while `Config.mergedApplied` is
  true, meaning the adapter holds the fully merged system+user tree. The flag
  is cleared when an apply starts and set again only after the merged reload
  finishes. An unchanged user tree is not rewritten.
- `sync.sh` snapshots the user file before deploying and verifies it is
  byte-identical after the deploy/restore. If a deploy step ever touches it,
  the snapshot is restored before migrations run.
- `generate-system-config.py` accumulates multi-line `()`/`[]`/`{}` values and
  their comments, so every literal default is in `defaults/system-config.json`.
  Tests pin the three list defaults and byte-stable regeneration.
- The merged and legacy mirrors are written from the applied adapter
  (`Layers.stripMeta(JSON.stringify(Config.options))`), so runtime markers are
  resolved and scripts see the same values Settings sees.
- `install.sh` seeds the default wallpaper into `user-overrides.json` on a
  fresh install. On an upgrade where only the legacy `config.json` exists, it
  writes the one-time diff against the shipped system defaults before
  verification, so no legacy choice is lost and Config does not migrate again.
- `applyValues()` assigns `keybinds.overrides` and `keybinds.seriesOverrides`
  whole, like a list, so user-defined keys can be added and removed without
  pre-existing leaves in the typed adapter.
- The user's lost rules are recovered from
  `config.json.before-lock-diag-20261125` (the last backup that still had
  them). The restore keeps the older schema's defaults: `pin: false`,
  `enabled: true`.

## Alternatives considered

- **Only document "use the runner".** Rejected: the docs already told agents
  to run `qs -p tests/shell-tests`, and the failure is silent.
- **Make `Config.filePath` a real redirect.** Rejected: the layered config has
  three files (system, user, merged), so one path cannot express it, and tests
  that never set the path would still hit the live file.
- **Have `sync.sh` merge the user file itself.** Rejected: sync does not know
  the schema; byte-identical preservation is the stronger guarantee.

## Consequences

- Running any hosted test no longer touches real user data.
- `Config.ready` is published only after the merged system+user tree has been
  applied to the adapter. Consumers that initialize once on `ready`
  (`HyprlandConfig` pushes the compositor settings, `Brightness` configures the
  keyboard backlight) therefore see the user layer, not the persisted
  merged.json or the typed defaults.
- `applyLayers()` treats an empty system layer as read instead of requiring a
  non-empty `systemTree`, so a machine without `defaults/system-config.json`
  still reaches `ready` and can persist user settings.
- A settings write is persisted only after the layer apply completes; the
  guard window is the short startup/hot-reload apply.
- `sync.sh` reports and repairs any accidental user-file modification.
- Regressions are pinned by `tst_config_persist.qml` (user round trip, stale
  adapter, only-the-changed-key saved, system defaults untouched, user value
  wins after a simulated reload, no runtime marker in the mirrors),
  `tests/test_sync_config_layers.py` (app rules survive sync and install
  seeding/migration) and `tests/test_config_precedence.py` (guard and sandbox
  wiring).
