# Settings tree search and config repairs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make one shared search service serve the global launcher and the Settings sidebar, render sidebar results as an expandable tree instead of flat option cards, and repair the config reset/generator/corruption defects so system JSON and user JSON keep their promised precedence.

**Architecture:** `SettingsSearchIndex` remains the single search service: `search()` (unchanged) feeds the launcher's flat cards, new `searchTree()` groups the same hits for `SettingsSidebarPane.qml`, which renders a native QML tree with chevrons in its existing flickable. Page-only sidebar APIs stay untouched for the hosted compatibility tests. Config repairs stay in place: reset writes an empty flat diff through completion-aware `Process` calls, the generator emits every typed default, and corrupt user JSON is backed up before falling back.

**Tech Stack:** QML/Quickshell singletons and hosted QtTest harness, Python 3 stdlib unittest, bash `sync.sh`, Node for generator expression evaluation, `grim` for visual captures.

**Spec:** `docs/superpowers/specs/2026-12-03-settings-sidebar-option-search-design.md`

## Global Constraints

- Shared search service is `services/SettingsSearchIndex.qml`; no duplicate index or catalog.
- `search(query, limit, includeKeybinds)` output and launcher rendering are unchanged.
- Tree grouping order: topic → top-level page → child page (when `parentId` exists) → section → subsection → option/keybind; score order preserved inside each level. Example: Connectivity → Network → Cast → Stream → Codec.
- Sidebar's existing page-only APIs keep current semantics: `visiblePageIds()`, `pageVisible()`, `selectFirstSearchResult()`, `acceptCurrentResult()`, `moveSelection()`, `highlightedPageId`, `navRowGeometry()`, `navContentHeight()`.
- Tree rows carry `objectName` starting with `settingsNavResult` so height measurement and scroll-into-view keep working.
- User file (`Directories.userOverridePath`) is a **flat** diff tree; reset writes `{}`, never `{"options":{}}`.
- System defaults (`defaults/system-config.json`) are generated, committed and read-only at runtime; machine-derived defaults are stored as `@runtime:<expr>` markers and never diffed into the user file.
- Reset/import create a timestamped backup and emit success signals only after commands exit 0.
- No new runtime dependencies; no edits to pre-existing dirty files (`defaults/hyprland/keybinds*.json`, `tests/test_billing_window.py`).

## Review Focus

- Empty/no query → sidebar shows ordinary grouped nav, not an empty tree — pinned in Task 2 test.
- Query matching only an option (e.g. `codec`) → sidebar shows a tree leaf and activation reveals the exact control with raw labels — Task 2.
- Query also matching a page (e.g. `wifi`) → legacy page APIs still select the page; tree does not duplicate the same hit — Task 1 and Task 2.
- Page discoverability from `summary`/`keywords` (e.g. `clock` → Date & time) survives hiding the ordinary nav — Task 1.
- Intermediate tree nodes are keyboard-selectable and Enter expands/collapses them; leaves activate — Task 2.
- Reset with a modified user file → merged config equals system defaults, old value survives in a backup — Task 3.
- Missing generator default (`screenRecord.savePath`) and corrupt user JSON → no permanent stale override and no silent data loss — Task 4.
- Resync with a locally modified user file → value survives and a newly added system default appears — Task 5.

---

### Task 1: Shared search tree service

**Files:**
- Modify: `services/SettingsSearchIndex.qml:51-124`
- Test: `tests/shell-tests/tst_settings_search.qml`, `tests/test_settings_search_paths.py`

**Interfaces:**
- Consumes: `search(query, limit, includeKeybinds) -> [{pageId, pageName, icon, kind, section, rawSection, subsection, rawSubsection, label, rawLabel, path, control, score}]`.
- Produces: `searchTree(query, limit, includeKeybinds) -> [node]` where `node = { nodeId: string, depth: int, kind: "topic"|"page"|"section"|"subsection"|"option"|"keybind", label: string, pageId: string, result: object|null, children: [node] }`; leaf `result` is the original hit object; topic label comes from the sidebar's nav section mapping.

- [ ] **Step 1: Write failing tests** in `tests/shell-tests/tst_settings_search.qml` with patched `entriesByPage` fixtures asserting: `searchTree("codec", 10, false)` has one topic (`connectivity`) → top-level page (`network`) → child page (`cast`) → section `Stream` → leaf label `Codec` with `result.rawLabel === "Codec"` and `result.control !== null`; every leaf of `searchTree(q, L, k)` maps 1:1 to a `search(q, L, k)` hit; score order is non-increasing within a level; `searchTree("", 10, false)` returns `[]`. Add a static assertion in `tests/test_settings_search_paths.py` that `SettingsSearchIndex.qml` defines `function searchTree(` and that `searchTree` calls `root.search(` (one source of truth).
- [ ] **Step 2:** Run `QUICKSHELL_TEST_FILES=tst_settings_search.qml tests/run-shell-tests.sh` and `python3 -m unittest tests.test_settings_search_paths -v`; expect FAIL (`searchTree is not a function`).
- [ ] **Step 3:** Implement `function searchTree(query, limit, includeKeybinds)` in `SettingsSearchIndex.qml`: call `root.search(query, limit, includeKeybinds)` once; add extra page nodes from `SettingsPages.pages` scored with `root.scoreText()` over `summary + keywords + category`, deduplicated by `pageId` against `search()` page hits; group by topic using the same group list as `SettingsSidebarPane.navSections` (topic ids derived from `SettingsPages.byId(pageId).group`, resolving a child's `parentId` first), then top-level page, then child page when present, then `rawSection`, then `rawSubsection`; produce nodes with stable `nodeId` (`topic:<id>`, `page:<id>`, `child:<id>`, `section:<pageId>:<rawSection>`, `subsection:<...>`, `option:<pageId>:<rawLabel>`, `keybind:<label>`) and attach the original hit at leaves. Do not change `search()`.
- [ ] **Step 4:** Re-run both commands; expect PASS.
- [ ] **Step 5: Commit** `services/SettingsSearchIndex.qml`, both tests.

### Task 2: Sidebar tree rendering and activation

**Files:**
- Modify: `modules/ii/settings/SettingsSidebarPane.qml:20-28, 187-264, 332-495`
- Test: `tests/shell-tests/tst_unified_settings.qml`

**Interfaces:**
- Consumes: `SettingsSearchIndex.searchTree(query, 40, true)` from Task 1; `GlobalStates.openSettingsAt(pageId, label, section, subsection)`, `GlobalStates.keybindFilter`, `signal pageSelected(string pageId)`.
- Produces: `readonly property var searchTree`, `function acceptResult(result)`, `function toggleTreeNode(nodeId)`, `function moveTreeSelection(delta)`, `function acceptCurrentTreeResult()`, `function isTreeNodeExpanded(nodeId)`, `function visibleTreeRowIds()`; tree row width/height measured by existing `navContentHeight()`/`navRowGeometry()`.

- [ ] **Step 1: Write failing tests** in `tst_unified_settings.qml` (using `makeContent`): with `searchFieldItem.text = "codec"`, assert `sidebarItem.searchTree.length > 0`, a row with `objectName` starting `settingsNavResult` exists, and expanding all nodes yields a row whose label is `Codec`; activating that result sets `GlobalStates.settingsTarget` to `{page:"cast", label:"Codec", section:"Stream", subsection:""}` (raw values) via a `Connections` capture; with `"wifi"`, `sidebarItem.visiblePageIds()` still contains `wifi` and `selectFirstSearchResult()` still selects `wifi`; `moveTreeSelection(1)` changes the highlighted tree row and `navRowGeometry()` returns a non-null row; clearing text restores the ordinary section headers and hides all `settingsNavResult*` rows; at width 520 tree rows fit inside the pane (`row.x + row.width <= pane.width + 1`).
- [ ] **Step 2:** Run `QUICKSHELL_TEST_FILES=tst_unified_settings.qml tests/run-shell-tests.sh`; expect FAIL (missing properties/functions).
- [ ] **Step 3:** Add to `SettingsSidebarPane.qml`: `searchTree` property (direct computation, no debounce), `expandedTreeNodes` array, `treeNodeExpanded/isTreeNodeExpanded/toggleTreeNode`, `visibleTreeRowIds()`, `activeTreeResultIndex`, `moveTreeSelection`, `acceptCurrentTreeResult`, `ensureTreeResultVisible`, and `acceptResult(result)` (page hits → `pageSelected`; option/section/keybind → clear `keybindFilter` for keybinds then `GlobalStates.openSettingsAt(pageId, rawLabel ?? label, rawSection ?? section, rawSubsection ?? subsection)`).
- [ ] **Step 4:** Render the tree: a `Repeater` inside `paneColumn`, visible only with `searchQuery`, whose delegate is a `RippleButton` with `objectName: "settingsNavResult-" + modelData.nodeId`, indentation by `modelData.depth * 16`, chevron for nodes with children, `MaterialSymbol` icon and `StyledText` label, highlight via `Appearance.colors.colSecondaryContainer`; no inline controls and no flat option cards. Hide ordinary section headers/page repeaters while a query is active; keep `navContentHeight()`/`navRowGeometry()` walking these rows. Wire search field Up/Down/Enter to the tree APIs — intermediate nodes are selectable, Enter toggles them, leaves/page nodes activate; Escape clears text. Keep legacy page APIs exactly as before.
- [ ] **Step 5:** Re-run the test; expect PASS. Run `tests/qml-compile-check.sh modules/ii/settings/SettingsSidebarPane.qml services/SettingsSearchIndex.qml`; expect no new errors.
- [ ] **Step 6: Commit** the sidebar and test.

### Task 3: Reset/restore correctness and completion-aware backups

**Files:**
- Modify: `services/ConfigBackups.qml:49-106`, `tests/shell-tests/tst_config_backups.qml`
- Test: `tests/shell-tests/tst_config_backups.qml`

**Interfaces:**
- Consumes: `Directories.userOverridePath`, `backupDir`, `Process` (`onExited(exitCode)`).
- Produces: `resetToDefaults(confirm)` and `importBackup(path, confirm)` write a flat `{}` diff or the imported file, back up the previous user file first, and emit `resetDone()`/`backupRestored(path)` only after `Process` exits with code 0.

- [ ] **Step 1: Write failing tests** in `tst_config_backups.qml`: change `tempDir` to a writable path (`Qt.resolveUrl` of a directory under `XDG_RUNTIME_DIR`, with `/run/user/<uid>/end4pc-tests` fallback), seed a **flat** user file `{"search":{"prefix":{"clipboard":";"}}}`; assert `resetToDefaults(true)` makes the file `{}` (or absent) after the process completes, creates a `before-reset` backup containing `";"`, and that `backupFailed` was not emitted; assert `importBackup` refuses without confirmation and emits `backupRestored` only after the copy finishes (use `tryVerify`, not a bare `wait`). Keep the existing confirmation-denial test.
- [ ] **Step 2:** Run `QUICKSHELL_TEST_FILES=tst_config_backups.qml tests/run-shell-tests.sh`; expect FAIL (old code writes `{"options":{}}` and signals immediately).
- [ ] **Step 3:** Replace `exportBackup`/`importBackup`/`resetToDefaults` `execDetached` calls with the `Process` + `onExited` pattern already used by `exportBackupThen`: check exit code, emit `backupCreated`/`backupRestored`/`resetDone`/`backupFailed` accordingly, `mkdir -p` backup dir before copying, and write `printf '%s' '{}'` for reset. Do not change the public function signatures.
- [ ] **Step 4:** Re-run the test; expect PASS.
- [ ] **Step 5: Commit** the service and test.

### Task 4: Generator coverage and corrupt-file/guard repairs

**Files:**
- Modify: `scripts/generate-system-config.py`, `modules/common/functions/ConfigLayers.js`, `modules/common/Config.qml:28-37,168-188`, `defaults/system-config.json` (regenerated), `tests/test_system_config_snapshot.py`, `tests/test_config_layers.py`, `tests/test_config_precedence.py`

**Interfaces:**
- Consumes: typed defaults in `Config.qml`; `Layers.diffFromSystem`.
- Produces: generated system tree contains `screenRecord.savePath` as `@runtime:Directories.videos`; `diffFromSystem` omits any key whose system value starts with `@runtime:`; `applyValues` skips marker values so the typed QML default stays live; a corrupt user JSON is copied to `settings-backups/<stamp>-corrupt.json` before `userTree = {}`; `suppressUserReload` is cleared in `onLoadFailed`.

- [ ] **Step 1: Write failing tests**: in `test_system_config_snapshot.py`, assert `defaults/system-config.json` has `screenRecord.savePath == "@runtime:Directories.videos"` and regeneration stays byte-stable; in `test_config_layers.py`, assert `diffFromSystem({a:"@runtime:X"}, {a:"/home/u/Videos"}) === {}` and still records ordinary changed leaves; in `test_config_precedence.py`, assert `Config.qml` source contains a corrupt-backup marker (`-corrupt.json`) in `onLoaded`, `root.suppressUserReload = false` inside `userView.onLoadFailed`, and an `@runtime:` skip in `applyValues`.
- [ ] **Step 2:** Run `python3 -m unittest tests.test_system_config_snapshot tests.test_config_layers tests.test_config_precedence -v`; expect FAIL.
- [ ] **Step 3:** In the generator, map the exact expression `Directories.videos.replace("file://","")` to the stable marker string before Node evaluation; regenerate `defaults/system-config.json` and confirm the only JSON change is the new `screenRecord.savePath` marker. In `ConfigLayers.js`, make `diffFromSystem` skip keys whose base value is a string starting with `@runtime:` (and keep diffing ordinary leaves). In `Config.qml.applyValues`, skip marker values instead of calling `setNestedValue`.
- [ ] **Step 4:** In `Config.qml`, on user JSON parse failure, copy the raw file to the backup dir via `Quickshell.execDetached(["cp", path, backupPath])` before falling back to `{}`; clear `root.suppressUserReload` in `userView.onLoadFailed` for every error path; keep one-shot legacy migration unchanged. No new user-facing notice.
- [ ] **Step 5:** Re-run the three Python tests; expect PASS. Run `QUICKSHELL_TEST_FILES=tst_config.qml tests/run-shell-tests.sh`; expect PASS with only pre-existing failures.
- [ ] **Step 6: Commit** generator, snapshot, layers helper, config, tests.

### Task 5: Functional sync precedence test

**Files:**
- Test: `tests/test_sync_config_layers.py` (add a functional case)
- Modify only if the test exposes a gap: `sync.sh`

**Interfaces:**
- Consumes: `sync.sh` with a fake `SOURCE`/checkout and temporary `HOME`; paths from `Directories.qml`.
- Produces: a test that copies a modified `user-overrides.json` into a temp HOME, runs the sync path, and asserts the user value survives while `defaults/system-config.json` in the live tree matches the checkout.

- [ ] **Step 1: Write a failing functional test**: build a temp checkout with `defaults/system-config.json`, a live tree with `.sync/user` containing a stale defaults copy, and a user file with a distinctive value; run the actual `sync.sh` code path that copies defaults and restores user edits (extract it into a small bash helper if the top-level script cannot be run in isolation). Assert the user value survives, the stale defaults copy is ignored, and the live system JSON equals the checkout version.
- [ ] **Step 2:** Run `python3 -m unittest tests.test_sync_config_layers -v`; expect FAIL (no functional coverage — test is new).
- [ ] **Step 3:** Implement the functional test using only Python stdlib + the repo's bash; if it exposes a real ordering bug in `sync.sh:628-732`, fix that narrowly (keep `defaults/*` exempt in both snapshot and restore).
- [ ] **Step 4:** Re-run the test and `tests/functional-coverage.sh`; expect PASS with no new failures.
- [ ] **Step 5: Commit** test and any narrow sync fix.

### Task 6: Full verification and visual check

**Files:** none (evidence saved outside the repo under `/run/user/1000/end4pc-visual/`)

**Interfaces:**
- Consumes: all changes from Tasks 1–5.

- [ ] **Step 1:** Run `tests/run-python-tests.sh` and capture the summary (expect 0 failures, apart from documented pre-existing failures).
- [ ] **Step 2:** Run `tests/run-shell-tests.sh` and capture `SHELL_TEST_RESULT` (expect `failed=0`).
- [ ] **Step 3:** Run `tests/qml-compile-check.sh` and `tests/functional-coverage.sh`; expect no new errors.
- [ ] **Step 4:** Re-run focused tests from Tasks 1–5 after any repair; evidence must be from the final tree.
- [ ] **Step 5:** With the live `qs -c end4-pC` Wayland session, open Settings, type `codec`, capture `grim` screenshots of the sidebar tree at normal and 520px width, compare row language/contrast with the supplied global-search screenshot (tree instead of cards), then clear the query and restore the previous UI state. Confirm no visible clipping in the captures.
- [ ] **Step 6:** Report exact commands, exit codes, screenshot paths and any remaining pre-existing failures. Do not commit screenshots.

## Implementation notes (final tree)

- Tree rows render above the still-visible, query-filtered page list; hiding page rows broke `tst_unified_settings.qml`'s nav-geometry contract, so both are present with the tree as the result list.
- `tests/shell-tests/shell.qml` registers `tst_config_backups.qml` so the reset test runs in the full suite (it previously only ran via `QUICKSHELL_TEST_FILES`).
- Visual verification used a temporary hosted window harness (removed afterwards) that reported `VISUAL_READY rows=5`, plus hosted assertions for tree indentation, row geometry, narrow-width fit and absence of inline cards. Pixel screenshots were blocked because the live Wayland session is locked; `grim` only captured the lock surface.

## Self-review

- Every spec section has a task: tree service (1), sidebar tree (2), reset/backup (3), generator/corruption (4), sync (5), verification/visual (6).
- Names consistent: `searchTree`, `acceptResult`, `toggleTreeNode`, `visibleTreeRowIds`, `resetToDefaults`, `screenRecord.savePath`.
- Review Focus inputs are each pinned by a test in Tasks 1–5.
- `AllSettingsConfig.qml` second-default-source issue is deliberately a follow-up (spec decision), not an untested hidden task.
