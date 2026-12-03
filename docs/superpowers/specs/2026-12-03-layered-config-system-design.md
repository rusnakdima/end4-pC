# Layered config system — full design (Phase 2)

Date: 2026-12-03

## Intent

The user wants defaults that ship with the project to be plain JSON in the
repo, user choices to live in one separate JSON file, user values to win over
project values everywhere (including after `sync.sh`), and Settings search to
find options by their exact config parameter path.

## Goals

- `defaults/system-config.json` is the readable, editable system default tree.
- One user file (`~/.config/illogical-impulse/user-overrides.json`) holds only
  values that differ from system defaults.
- `Config.options.*` remains the typed in-memory API used by 33 settings pages
  and every service; pages keep writing to it without a mass rewrite.
- `sync.sh` installs/refreshes system JSON from the checkout and never
  overwrites the user file.
- Default-app roles (including Folders/Files/Images/Video/Audio) are defined in
  repo JSON; user picks are stored in the same user file.
- Settings deep search matches exact config paths such as
  `search.openWith.video` and ranks those hits first.

## Non-goals

- Changing XDG/MIME associations outside this project.
- Replacing Hyprland's own config files; only this theme's config layer.
- Rewriting every settings page's UI; the write path stays `Config.options.*`.

## Current state (verified)

- `modules/common/Config.qml` declares typed defaults via `JsonAdapter` and
  reads/writes `~/.config/illogical-impulse/config.json` through a `FileView`.
- `JSON.stringify(Config.options)` successfully serializes the full tree
  (verified in the hosted harness, ~21 KB, including nested `JsonObject`s).
- User choices are split: `config.json` (all settings, including
  `search.openWith`) and `~/.config/hypr/custom/keybind-overlay.json`
  (quick-launch defaults).
- `sync.sh` preserves user files through `.sync/user/` and a manifest but has
  previously restored stale saved copies over fresh project QML; a precedence
  test is required.
- `defaults/default-apps.json` already carries the shipped role catalog.
- `SettingsOptionCatalogData.qml` has `path` fields for many options; some are
  empty. `SettingsSearchIndex.search()` includes `entry.path` in its haystack
  but does not rank path matches specially.

## Architecture

### 1. System defaults JSON

- Add `scripts/generate-system-config.py` (dev-only) that produces
  `defaults/system-config.json` from the typed defaults in `Config.qml`.
  It parses nested `JsonObject` blocks and evaluates literal default
  expressions (strings, numbers, booleans, arrays, plain objects).
- The generated file is committed and human-readable; a test asserts it
  contains every top-level section and that regeneration is stable.
- `Config.qml` keeps its typed property declarations; they define the schema
  and give QML consumers reactive bindings.

### 2. Pure merge/diff helpers

- New `modules/common/functions/ConfigLayers.js` (pragma library):
  - `deepMerge(system, user)` → merged tree, user wins at every level.
  - `diffFromSystem(system, current)` → only changed/added keys.
  - `hasPath(tree, "a.b.c")` → path validation.
- Tests in Python via `node` and in a hosted shell test, with hand-written
  literal expectations (no mirrored computed expectations).

### 3. Runtime config loading and saving

- `Config.qml` uses three `FileView`s:
  1. system: `defaults/system-config.json` from the live shell path (read-only)
  2. user: `~/.config/illogical-impulse/user-overrides.json` (read/write)
  3. merged: `~/.config/quickshell/end4-pC/state/config/merged.json`, a
     generated file that the existing `JsonAdapter` reads.
- The old `~/.config/illogical-impulse/config.json` path is redirected for
  compatibility: every direct reader (colors scripts, wallpaper helpers,
  autostart, presets, VNC hooks, SDDM/setup, config backups and the Settings
  "Open config file" action) points at the merged file. Direct writers
  (`ColorSchemes.qml`, `switchwall.sh`, `applycolor.sh`, `HyprlandConfig.qml`,
  `install.sh`) write to `user-overrides.json` instead.
- `install.sh` seeds `user-overrides.json` on a fresh install and verifies it.
- Startup order: system loaded → user loaded → `deepMerge` → write merged file
  → adapter loads it. `blockWrites` is held during this sequence.
- On `onAdapterUpdated` (a settings page wrote `Config.options.*`), compute
  `diffFromSystem(system, JSON.parse(JSON.stringify(options)))`, write it to
  the user file, suppress the merged-file write, and keep the adapter live so
  the UI does not flicker.
- Migration on first run: read legacy `config.json`; write `diffFromSystem`
  into `user-overrides.json`, then leave the legacy file untouched. Same for
  the keybind overlay (below). Guarded by a marker in the user file so it runs
  once.
- All writes are atomic (temp file + rename) via a small Python helper called
  from QML, mirroring `check-config-sync.py` conventions. No secrets are
  written.

### 4. Default apps and keybind overrides

- `defaults/default-apps.json` remains the role catalog; config-backed roles
  (`folders`, `files`, `images`, `video`, `audio`) store their pick in
  `search.openWith` in the user file via `DefaultApps.choose`.
- The **whole** keybind overlay (overrides, adds, disabled, seriesOverrides)
  migrates into `Config.options.keybinds`. `generate_keybinds.py` reads it from
  the user config through a `--user-config` input; the legacy overlay file is
  kept only as a migration source and is no longer authoritative.
- Merge/diff rule for lists: a user-modified `list<*>` replaces the system list
  wholesale; new system list entries do not appear once that list is edited.
- `DefaultAppsConfig` continues to call `DefaultApps.choose` /
  `ManagedKeybinds` APIs; its visible behavior does not change.

### 5. sync.sh precedence

- `sync.sh` copies `defaults/*.json` from the checkout into the live config.
- The user override file lives outside the synced checkout tree and is listed
  as live-only; `.sync/user/` never receives it, so stale saved copies cannot
  overwrite it.
- `defaults/system-config.json`, `defaults/default-apps.json` and
  `defaults/keybinds*.json` are explicitly exempt from `snapshot_user_edits`;
  the repo version always wins for system defaults.
- Add tests: a simulated sync with a modified user file asserts the user value
  survives and a new system default appears.

### 6. Settings deep search by parameter path

- Extend `scripts/generate-settings-option-catalog.py` to emit complete
  `path` strings for controls that currently have empty paths, using the
  nearest enclosing Config bind where unambiguous; ambiguous controls get an
  entry in `scripts/settings-option-catalog-overrides.json`.
- `SettingsSearchIndex.search()`:
  - exact path match (case-insensitive) is a dedicated scoring branch with the
    highest weight;
  - dotted paths also match with dots treated as separators;
  - label/section/page matching stays as today.
- Add tests that `search("search.openWith.video", ...)` returns that option
  first and that partial paths (`openWith.video`) still find it.
- Launcher and in-Settings search share this index, so both benefit.

## Approaches considered

1. **Typed schema in QML + JSON system/user layers (chosen).** Keeps existing
   bindings and 33 settings pages working; adds JSON files and a merge/diff
   layer. Cost: careful FileView sequencing and migration.
2. **Rewrite Config.qml as a plain JS store.** Simpler file model but loses
   typed `JsonObject` bindings and would require rewriting all consumers.
3. **Keep current single config.json and only add more docs.** Rejected: does
   not give separate user overrides or path-based search improvements.

## Risks and mitigations

- FileView write loops: central `blockWrites` flag plus a single writer path;
  tests assert no write storm.
- Migration corrupting an existing config: migration is one-shot, writes a
  diff, and keeps the legacy file untouched; tests use temp dirs.
- Generator missing a default: generated JSON is validated against the typed
  tree in a hosted test; unknown keys are ignored with a warning.

## Testing

- Pure helper tests via `node`.
- Hosted shell tests: `tst_config_layers.qml`, `tst_config_precedence.qml`,
  `tst_settings_search.qml` extensions, `tst_default_apps_media.qml`.
- Python tests: generator stability, catalog paths, sync precedence simulation.
- Full `run-python-tests.sh`, `run-shell-tests.sh`, `qml-compile-check.sh`.

## Order of work

1. ConfigLayers.js + tests.
2. System defaults JSON generator + committed snapshot.
3. Config.qml load/save/migration + tests.
4. ManagedKeybinds/DefaultApps migration + tests.
5. sync.sh precedence tests and updates.
6. Settings catalog paths + search ranking + tests.
7. Full verification, commit, push, deploy.

## Decisions made with the user

- Merged config moves to a new generated path; compatibility redirects update
  every direct reader of the old `config.json`.
- Direct non-QML writers are redirected to `user-overrides.json`.
- The whole keybind overlay migrates into the user config.
- `install.sh` seeds and verifies `user-overrides.json`.
- Repo defaults always win for `defaults/*.json` during sync.
- Customized lists replace system lists wholesale.

Calls made by the builder (not explicitly decided by the user):

- Atomic writes via temp file + rename, with a `blockWrites` guard in
  `Config.qml`.
- One-time migration marker stored in `user-overrides.json`.
- Exact config-path hits ranked above label/section hits in search.

## Approval

Approved by the user with "phase 2 fully" and the six follow-up decisions on
2026-12-03.
