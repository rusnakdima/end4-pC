# Settings sidebar option search + layered config correctness — design

Date: 2026-12-03

## Intent (user's words)

> "in settings in search add same logic search content as like in global search that me show in list result search in sidebar in settings list result founded options . also review logic on configs that theme @end4-pC/ provided system configs in json format and user changes in user configs in json format that don't touched when i resync and user configs privileges over system and i can restore user configs to system if i make this system. go thinking and prepare plan and need start implementation and all testing and visual testing"

> "so. let's make unified service/lofic for both location and in settings need display list in sidebar as like in global search panel, but otpud in tree list format instead of style options in global search"

Two requests: (A) make one shared search service/logic for both the global search panel and the Settings sidebar, and show found options in the sidebar as a **tree list** (category → page → section → option) rather than the flat option-card style used in global search; (B) review and correct the system-JSON / user-JSON config layering so resync never touches user values, user values win, and "restore user config to system" actually works.

> **Superseded 2026-12-03:** `searchTree` is now page → section → option and searches only visible words, not config paths. See `2026-12-03-settings-search-vocabulary-design.md`.

## Current state (verified)

- The live Settings shell is `UnifiedSettingsContent.qml`, which loads `SettingsSidebarPane.qml`. Its search (`matchesQuery`, `visiblePageIds`) only filters page names/ids/groups/summaries — no option content.
- Global search (`LauncherSearch.qml:1103-1125`) and the legacy `SettingsSearchPane.qml` both query `SettingsSearchIndex.search(query, limit, includeKeybinds)`. That index searches `SettingsOptionCatalog` entries by label, section, page name and **exact config path** (score 200), returns `{pageId, pageName, icon, kind, section, rawSection, subsection, rawSubsection, label, rawLabel, path, control, score}` and deep-links via `GlobalStates.openSettingsAt(pageId, rawLabel, rawSection, rawSubsection)`; `ContentPage.goTo()` scrolls and flashes the exact control.
- Config: `defaults/system-config.json` (generated, read-only), `~/.config/illogical-impulse/user-overrides.json` (flat diff tree, user wins via `ConfigLayers.deepMerge`), generated merged file for the typed `JsonAdapter`. `sync.sh:646,721` exempts `defaults/*` from the `.sync/user/` edit layer; user file lives outside the synced tree. `ConfigBackups.resetToDefaults()` exists in Settings → Config & Backups.

## Gaps found in the config review

1. `services/ConfigBackups.qml:102` writes `{"options":{}}` to the user file, but the user file is a **flat** tree. `setNestedValue` rejects the junk key, so overrides disappear but reset-to-system is never asserted to equal the shipped defaults.
2. `modules/common/Config.qml:1324` `screenRecord.savePath` uses `Directories.videos.replace(...)`; the generator skips it, so it is absent from `defaults/system-config.json` and becomes a permanent stale override on every first write/reset.
3. Corrupt user JSON silently becomes `{}` (`Config.qml:174-175`) and is then overwritten; no backup, no notice.
4. `exportBackup`, `importBackup`, `resetToDefaults` emit success before async `cp`/`printf` completes; only `exportBackupThen` waits for `Process.onExited`.
5. `suppressUserReload` is cleared only in `onLoaded`, never in `onLoadFailed` — a failed suppressed write can freeze user reloads.
6. `AllSettingsConfig.qml:18-25` keeps a second hardcoded default source (`ConfigOptionCatalog.qml`), which can drift from the system JSON.
7. No functional test runs `sync.sh` against a temp HOME; `test_sync_config_layers.py` is static only.

## Goals / non-goals

Goals: sidebar result list of matched options (and page hits) using the shared index; exact-path ranking reused; clicking a result reveals the exact control; keep current page-only APIs and unclipped narrow layout working; fix gaps 1–5 and 7; add regression + visual evidence.

Non-goals: rewriting the config system or Settings pages; changing global launcher behaviour; changing XDG/MIME associations; rewriting every settings page's UI.

## Approaches (chosen marked ✓)

**A. Sidebar search results**

1. ✓ **One shared search service, two renderings.** `SettingsSearchIndex` is the single source of truth for both surfaces. It keeps `search()` (flat, scored) for the global launcher and gains `searchTree()` (same hits, grouped by category → page → section/subsection → option) for the sidebar. The sidebar renders that tree inside its existing flickable with expand/collapse rows; global search keeps its current flat option cards. Page hits emit `pageSelected`, option/keybind hits call `GlobalStates.openSettingsAt`. Keep the existing page-only model/APIs untouched for compatibility and for no-query navigation. Cost: one small tree-builder in the shared index plus tree-aware selection in the sidebar.
2. **Separate sidebar-only index/parser.** Would duplicate matching and ranking logic — rejected by the explicit "unified service/logic for both location" requirement.
3. **Reuse `SettingsSearchPane` as a popup overlay.** Already has option rows, but a 320px popup under the field is not an in-sidebar tree and was explicitly rejected by the earlier layout design (`2026-11-27-settings-unified-layout-design.md:150-151`).

**B. Config correctness**

1. ✓ **In-place repairs** to reset payload, generator coverage, corruption handling, async backup signalling, reload guard, and a functional sync test. Preserves the already-approved layered architecture and all typed bindings.
2. **Rewrite `Config.qml` as a plain JS store.** Rejected: loses typed `JsonObject` reactivity and would force a mass rewrite of all settings pages.

## How it will be built

### A. Sidebar search

- `services/SettingsSearchIndex.qml` (the unified service, used by launcher + sidebar)
  - Keep `search()` unchanged for the global panel — flat, score-sorted, exact-path boost; launcher behaviour must not change.
  - Add `searchTree(query, limit, includeKeybinds)`: calls `search()` once, then groups hits into a deterministic tree: `topic` (sidebar nav section derived from `SettingsPages` group, using `parentId` when the hit is a child page) → top-level `page` → child page when present → `section/subsection` (raw catalog values, translated for display) → leaf `option`/`keybind`. Example: Connectivity → Network → Cast → Stream → Codec. `page` hits appear as nodes with their own `pageId`. Each leaf keeps the full result object (`rawLabel`, `rawSection`, `rawSubsection`, `control`) so the sidebar can deep-link. Preserve score order within each level; expose a stable `nodeId`/`depth`/`children` shape that a Repeater can render.
  - To keep the sidebar's current page discoverability (`summary`/`keywords`/`category`, e.g. "clock" → Date & time) without changing `search()` or adding a second index, `searchTree()` adds extra page nodes from `SettingsPages.pages` scored with the same `scoreText()` helper and deduplicated by `pageId` against `search()` page hits. Up/Down selects intermediate nodes too (they are real rows); Enter toggles an expandable node and activates a leaf/page node.
- `modules/ii/settings/SettingsSidebarPane.qml`
  - Add `readonly property var searchTree: root.searchQuery ? SettingsSearchIndex.searchTree(root.searchQuery, 40, true) : []` (computed directly: ~400 entries, no debounce, so tests stay synchronous).
  - Add `acceptResult(result)` → `pageSelected(pageId)` for page hits, else clear `GlobalStates.keybindFilter` for keybinds and call `GlobalStates.openSettingsAt` with raw label/section/subsection (same as `SettingsSearchPane.accept`).
  - Add expand/collapse for tree nodes, plus `activeResultIndex`, `moveSelection(delta)`, `acceptCurrentResult()` semantics for the tree's **visible leaf/page rows**; tree rows get `objectName: "settingsNavResult-<nodeId>"` so `navContentHeight()`/`navRowGeometry()` can measure them and arrow-key scrolling still works.
  - Search field Up/Down/Enter operate the tree rows; Escape clears the query. Existing `visiblePageIds()/pageVisible()/selectFirstSearchResult()/highlightedPageId` keep their page-only semantics for the compatibility tests and no-query navigation; new tree-specific APIs are named separately where they must diverge.
  - New tree repeater inside `paneColumn`, visible only with a query, above the ordinary section headers and page rows. The page list stays visible (still filtered by the query) because the hosted nav-geometry tests require measurable page rows during a query; the search result list is the tree, with no flat option cards or inline controls. Rows are indented text + chevron/icon hierarchy reusing `RippleButton`, `MaterialSymbol`, `StyledText` and `Appearance` tokens — the flat option-card style stays in global search.
- `SettingsOptionCatalog` remains the shared data source; no duplicate index.

### B. Config repairs

- `services/ConfigBackups.qml`: reset writes a flat empty diff (`{}`) to the user file via a `Process` with `onExited` exit-code check (backup first, success signals only after both operations succeed); use the same completion-aware path for `importBackup`; keep backups of the pre-reset/import user file.
- `scripts/generate-system-config.py`: emit `screenRecord.savePath` as a stable **runtime marker** (`@runtime:Directories.videos`) instead of a machine-specific literal — the typed QML default remains authoritative at runtime. `ConfigLayers.diffFromSystem()` ignores paths whose system value is such a marker, so no stale override is ever written; `applyValues()` skips markers so the typed default survives. Regenerate `defaults/system-config.json`; `tests/test_system_config_snapshot.py` asserts the marker and `tests/test_config_layers.py` asserts the diff exclusion.
- `modules/common/Config.qml`: back up a corrupt user JSON to `settings-backups/<stamp>-corrupt.json` before falling back to `{}`; clear `suppressUserReload` in `onLoadFailed`; keep legacy migration one-shot. No new user-facing notice (builder call: backup + fallback is sufficient; a toast would add a new UI surface without changing recovery behaviour).
- `modules/ii/settings/pages/AllSettingsConfig.qml`: read reset defaults from the system JSON/catalog source instead of a second hardcoded list, if the diff is small; otherwise document as follow-up.
- Tests: `tests/shell-tests/tst_config_backups.qml` asserts reset makes merged values equal `defaults/system-config.json`; new functional `tests/test_sync_config_layers.py` case with temp HOME asserts modified user value survives sync and a new system default appears; `test_config_precedence.py` asserts corrupt-file backup and reload-guard paths.

## Testing & visual evidence

- Focused: `QUICKSHELL_TEST_FILES=tst_unified_settings.qml tests/run-shell-tests.sh`, `tst_settings_option_catalog.qml`, `tst_config_backups.qml`, `tst_config_precedence.qml`, plus Python focused tests.
- New hosted assertions in `tst_unified_settings.qml`: query "codec" yields a tree path (topic → Cast → Stream → Codec); expanding/collapsing nodes changes visible rows; option activation sets `GlobalStates.settingsTarget` with raw label/section; "wifi" still selects the page via legacy APIs; keyboard moves within visible tree rows and scrolls them into view; narrow (520px) sidebar still shows rows without clipping.
- New hosted assertions for the shared service: `searchTree()` groups the same hits as `search()` (no result lost or duplicated), score order preserved, and `search()` output for the launcher is unchanged.
- Full: `tests/run-python-tests.sh`, `tests/run-shell-tests.sh`, `tests/qml-compile-check.sh`, `tests/functional-coverage.sh`.
- Visual: with the live `qs -c end4-pC` Wayland session, open Settings, type "codec" and capture screenshots with `grim`; compare row layout/contrast against the supplied global-search screenshot, check 520px width, then restore the previous UI state. Save captures outside the repo.

## Decisions

1. Sidebar layout: **unified shared service, tree-list rendering** (user's follow-up). Global search keeps its flat option-card style.
2. "Restore user configs to system": **reset user overrides so values return to shipped system defaults** was my recommendation; the user did not object and asked to proceed, so this is the adopted interpretation. Promoting current values into a new system snapshot is a separate, future action and is not in scope.

Builder calls (settled by the builder, not explicitly by the user): stable runtime marker for `screenRecord.savePath`; sidebar-only page-metadata hits added inside the shared service; intermediate tree nodes selectable with Enter toggling them; no user-facing corrupt-file notice (backup + fallback only); no new hosted `tst_config_precedence.qml` (static checks + `tst_config_backups.qml` cover the behaviour).

## Approval

User approved proceeding with the unified shared service and tree-list sidebar on 2026-12-03. Builder check completed; decisions above folded in.
