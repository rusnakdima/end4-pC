# Layered Config System Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship all theme defaults as repo JSON, keep every user choice in one separate JSON file that wins over defaults, and make Settings search find options by exact config parameter path.

**Architecture:** `Config.qml` keeps its typed `JsonAdapter` as the in-memory API; three `FileView`s load repo defaults, user overrides and a generated merged file. A pure JS layer does merge/diff. Managers (keybinds, default apps) and scripts read or write the user file, while `sync.sh` only owns the repo default files. Settings search uses the existing option catalog plus exact-path ranking.

**Tech Stack:** QML/Quickshell `JsonAdapter` + `FileView`, pure QML/JS helpers tested with Node, Python generators/tests, hosted QtTest harness, bash `sync.sh`/`install.sh`.

**Spec:** `docs/superpowers/specs/2026-12-03-layered-config-system-design.md`

## Global Constraints

- Merged config path: `~/.config/quickshell/end4-pC/state/config/merged.json`.
- User file: `~/.config/illogical-impulse/user-overrides.json`; it holds only differences from system defaults.
- System defaults file: `defaults/system-config.json`, generated, committed, repo wins on sync.
- Legacy `~/.config/illogical-impulse/config.json` is read for one-time migration and never written by the shell after migration.
- Non-QML writers redirect to `user-overrides.json`.
- Whole keybind overlay (overrides, adds, disabled, seriesOverrides) migrates into `Config.options.keybinds`.
- Customized lists replace system lists wholesale.
- `sync.sh` exempts `defaults/*.json` from the user-edit layer.
- `install.sh` seeds and verifies `user-overrides.json`.
- No new runtime dependencies; Python 3 stdlib, Node for helper tests, existing `qs`.

## Review Focus

- Missing/corrupt user JSON → system defaults still load and shell stays usable — pinned in Task 3.
- New system default added after a user customized that section → merged for untouched keys — pinned in Task 1 and Task 3.
- Customized list → whole-list replacement, no surprise index merging — pinned in Task 1.
- Legacy keybind overlay migration runs exactly once and is idempotent — pinned in Task 4.
- Stale `.sync/user/` copy of a defaults file must never beat the repo — pinned in Task 5.

---

### Task 1: Pure config layer helpers

**Files:**
- Create: `modules/common/functions/ConfigLayers.js`
- Test: `tests/test_config_layers.py`, `tests/shell-tests/tst_config_layers.qml`

**Interfaces:**
- Produces: `deepMerge(system, user) -> object` (objects deep-merged, user wins; arrays replaced wholesale); `diffFromSystem(system, current) -> object` (only changed/added keys); `hasPath(tree, "a.b.c") -> bool`.

- [ ] **Step 1: Write failing Node-based tests** in `tests/test_config_layers.py` with literal fixtures: nested object override, array wholesale replacement, diff containing only changed leaf, diff empty for identical trees, false path for missing path.
- [ ] **Step 2:** Run `python3 -m unittest tests.test_config_layers -v`; expect FAIL (module missing).
- [ ] **Step 3:** Implement the three functions in `ConfigLayers.js` with `.pragma library`; no QML imports.
- [ ] **Step 4:** Run the same command; expect PASS.
- [ ] **Step 5:** Add `tests/shell-tests/tst_config_layers.qml` importing the helper and asserting the same literal values through QML; register it in `tests/shell-tests/shell.qml`; run `QUICKSHELL_TEST_FILES=tst_config_layers.qml tests/run-shell-tests.sh`; expect PASS.
- [ ] **Step 6: Commit** `ConfigLayers.js`, both tests, `shell.qml`.

### Task 2: System defaults JSON generator

**Files:**
- Create: `scripts/generate-system-config.py`, `defaults/system-config.json`, `tests/test_system_config_snapshot.py`

**Interfaces:**
- Consumes: typed declarations in `modules/common/Config.qml`.
- Produces: deterministic JSON tree of all declared defaults; script exits non-zero on an unparseable default expression and prints the offending line.

- [ ] **Step 1: Write failing tests** asserting: generated file is valid JSON, contains hand-written paths `search.prefix.clipboard == ";"`, `voiceAssistant.enabled == true`, `stt.streaming == true`, `launcher.pinnedApps` is a list, and regeneration is byte-stable into a temp file.
- [ ] **Step 2:** Run `python3 -m unittest tests.test_system_config_snapshot -v`; expect FAIL.
- [ ] **Step 3:** Implement the generator: parse `JsonObject {` nesting and `property <type> <name>: <expr>` lines; evaluate pure literal expressions with Node (`node -e`, repo-controlled input only); skip comments; abort on non-literal expressions. Write with `json.dumps(indent=2, ensure_ascii=False)`.
- [ ] **Step 4:** Run the generator and the tests; expect PASS and a committed snapshot.
- [ ] **Step 5: Commit** generator, snapshot, test.

### Task 3: Layered Config.qml load/save/migration

**Files:**
- Modify: `modules/common/Config.qml`, `modules/common/Directories.qml`
- Test: `tests/shell-tests/tst_config_precedence.qml`

**Interfaces:**
- Consumes: `ConfigLayers.deepMerge/diffFromSystem/hasPath` (Task 1), `defaults/system-config.json` (Task 2).
- Produces: `Config.options.*` unchanged for all consumers; env override `END4PC_CONFIG_ROOT` pointing tests at a temp config tree.

- [ ] **Step 1: Write failing hosted test** with a temp config root: corrupt/missing user file still yields `search.prefix.clipboard == ";"`; a user value `search.openWith.video = "mpv"` overrides system `""`; after simulating a settings write via `Config.setNestedValue`, user JSON contains only that changed key; migration from a legacy config with one changed key writes only that diff and is idempotent.
- [ ] **Step 2:** Run `QUICKSHELL_TEST_FILES=tst_config_precedence.qml tests/run-shell-tests.sh`; expect FAIL.
- [ ] **Step 3:** Add three `FileView`s in `Config.qml` (system, user, merged) and a `blockWrites` guarded sequence: load system → load user → `deepMerge` → write merged → adapter loads. On `onAdapterUpdated`, `diffFromSystem` → write user file, no merged rewrite.
- [ ] **Step 4:** Add one-time migration from legacy `config.json` into the user file with a marker field; honor `END4PC_CONFIG_ROOT` in `Directories.qml` for tests.
- [ ] **Step 5:** Run the test; expect PASS. Run full `tests/run-shell-tests.sh`; only pre-existing failures allowed.
- [ ] **Step 6: Commit** `Config.qml`, `Directories.qml`, test.

### Task 4: Move the whole keybind overlay into user config

**Files:**
- Modify: `modules/common/Config.qml`, `services/ManagedKeybinds.qml`, `scripts/hyprland/generate_keybinds.py`
- Test: `tests/shell-tests/tst_managed_keybinds_user_config.qml`, `tests/test_keybind_user_config.py`

**Interfaces:**
- Consumes: `Config.options.keybinds` typed JsonObject from Task 3.
- Produces: `Config.options.keybinds.{overrides,adds,disabled,seriesOverrides}`; generator accepts `--user-config FILE` and reads `keybinds` from it; legacy overlay used only when user config lacks `keybinds`.

- [ ] **Step 1: Write failing tests** asserting generated Lua contains a migrated override and add, and that migration runs once (second run does not duplicate).
- [ ] **Step 2:** Run the tests; expect FAIL.
- [ ] **Step 3:** Add the typed `keybinds` object to `Config.qml`; change `ManagedKeybinds` to read/write it with a legacy fallback; add `--user-config` to the generator.
- [ ] **Step 4:** Run tests and `python3 scripts/hyprland/validate_keybind_catalog.py`; expect PASS (no `--bless`).
- [ ] **Step 5: Commit** all four files and tests.

### Task 5: sync.sh and install.sh ownership boundaries

**Files:**
- Modify: `sync.sh`, `install.sh`, `tests/test_config_sync.py` (or new `tests/test_sync_config_layers.py`)
- Test: new Python test with a temp HOME and fake checkout.

**Interfaces:**
- Consumes: system/user config paths from Task 3.
- Produces: sync copies `defaults/*.json` from checkout over live system files and never touches `user-overrides.json`; install seeds and verifies it.

- [ ] **Step 1: Write failing tests** for: a stale `.sync/user/quickshell/defaults/system-config.json` is ignored; a modified `user-overrides.json` survives sync; install creates a valid user file and verification passes.
- [ ] **Step 2:** Run the test; expect FAIL.
- [ ] **Step 3:** Exempt `defaults/*.json` from `snapshot_user_edits`/`restore_user_edits`; add `user-overrides.json` to live-only paths; update `install.sh` seeding and checks.
- [ ] **Step 4:** Run test and `tests/functional-coverage.sh`; expect no new failures.
- [ ] **Step 5: Commit**.

### Task 6: Compatibility redirects for config.json readers/writers

**Files:**
- Modify: scripts listed by the review (colors scripts, `switchwall.sh`, `applycolor.sh`, wallpaper helper, `autostart.py`, presets, VNC hooks, SDDM setup, `ConfigBackupsConfig.qml`, Settings "Open config file" action, `HyprlandConfig.qml`)
- Test: `tests/test_config_path_redirects.py`

**Interfaces:**
- Consumes: merged and user paths from Task 3.
- Produces: readers use merged path; writers use user-overrides path.

- [ ] **Step 1: Write a failing static test** naming each file and expected target path token; expect FAIL.
- [ ] **Step 2:** Update each file to the correct path; do not change their behavior otherwise.
- [ ] **Step 3:** Run the test and the full Python suite; expect PASS.
- [ ] **Step 4: Commit**.

### Task 7: Settings deep search by config path

**Files:**
- Modify: `scripts/generate-settings-option-catalog.py`, `services/SettingsOptionCatalogData.qml`, `services/SettingsSearchIndex.qml`
- Test: `tests/test_settings_search_paths.py`, `tests/shell-tests/tst_settings_search.qml`

**Interfaces:**
- Consumes: catalog entries with `path` fields.
- Produces: complete paths where unambiguous; exact-path matches rank above label matches; partial dotted paths still match.

- [ ] **Step 1: Write failing tests**: `search("search.openWith.video", ...)` first result path equals that string; `search("openWith.video", ...)` finds it; a label-only query still works.
- [ ] **Step 2:** Run tests; expect FAIL.
- [ ] **Step 3:** Extend generator to fill empty paths from nearest enclosing Config bind using overrides file for ambiguity; add a dedicated exact-path score branch in `SettingsSearchIndex.search()`.
- [ ] **Step 4:** Regenerate catalog and run tests, full Python and shell suites; expect PASS with only pre-existing failures.
- [ ] **Step 5: Commit**.

## Self-review

- Every spec section has a task: JSON defaults (2), single user file (3), precedence (1/3/5), default apps (already shipped, consumed in 3), sync (5), install (5), deep search (7).
- Types/names consistent: `deepMerge`, `diffFromSystem`, `hasPath`, `Config.options.keybinds`, `user-overrides.json`, `merged.json`.
- Review Focus inputs each have a test in Tasks 1, 3, 4 and 5.
