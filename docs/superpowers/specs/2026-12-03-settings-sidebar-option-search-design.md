# Settings sidebar option search + layered config correctness — design

Date: 2026-12-03

## Intent (user's words)

> "in settings in search add same logic search content as like in global search that me show in list result search in sidebar in settings list result founded options . also review logic on configs that theme @end4-pC/ provided system configs in json format and user changes in user configs in json format that don't touched when i resync and user configs privileges over system and i can restore user configs to system if i make this system. go thinking and prepare plan and need start implementation and all testing and visual testing"

Two requests: (A) make the Settings sidebar search show a list of **found options**, using the same content-search logic as the global launcher search; (B) review and correct the system-JSON / user-JSON config layering so resync never touches user values, user values win, and "restore user config to system" actually works.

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

1. ✓ **Unified ranked result list in the sidebar flickable.** When the query is non-empty, render `SettingsSearchIndex.search(query, 20, true)` as flat rows (icon, breadcrumb, label, inline control, "Go" affordance) in the same flickable as the nav list; page hits emit `pageSelected`, option/keybind hits call `GlobalStates.openSettingsAt`. Keep the existing page-only model/APIs untouched for compatibility and for no-query navigation. Cost: two small selection models (page list + result list) with clearly separated names.
2. **Extra "Search results" section above the page list.** Less invasive, but two nested lists compete for the narrow sidebar and still show unmatched pages — weaker match to "same logic ... in sidebar list".
3. **Reuse `SettingsSearchPane` as a popup overlay.** Already has option rows, but a 320px popup under the field is not an in-sidebar list and was explicitly rejected by the earlier layout design (`2026-11-27-settings-unified-layout-design.md:150-151`).

**B. Config correctness**

1. ✓ **In-place repairs** to reset payload, generator coverage, corruption handling, async backup signalling, reload guard, and a functional sync test. Preserves the already-approved layered architecture and all typed bindings.
2. **Rewrite `Config.qml` as a plain JS store.** Rejected: loses typed `JsonObject` reactivity and would force a mass rewrite of all settings pages.

## How it will be built

### A. Sidebar search

- `modules/ii/settings/SettingsSidebarPane.qml`
  - Add `readonly property var searchResults: root.searchQuery ? SettingsSearchIndex.search(root.searchQuery, 20, true) : []` (computed directly: ~400 entries, no debounce, so tests stay synchronous).
  - Add `searchResultBreadcrumb(result)` (category/path from `SettingsPages`, same shape as `SettingsSearchPane.breadcrumbOf`) and `acceptSearchResult(result)` → `pageSelected(pageId)` for page hits, else clear `GlobalStates.keybindFilter` for keybinds and call `openSettingsAt` with raw label/section/subsection.
  - Add `activeSearchResultIndex`, `moveSearchSelection(delta)`, `acceptCurrentSearchResult()`, `acceptFirstSearchResult()`, `ensureResultVisible(index)`; new rows get `objectName: "settingsNavResult-<i>"` so `navContentHeight()`/`navRowGeometry()` can measure them.
  - Search field Up/Down/Enter operate the unified result list; Escape clears the query; existing `visiblePageIds/selectFirstSearchResult/acceptCurrentResult/moveSelection/highlightedPageId` keep their current page-only semantics and behaviour.
  - New flat result repeater inside `paneColumn`, visible only with a query; section headers and page repeaters hidden while results are shown. Row visuals reuse `RippleButton`, `MaterialSymbol`, `StyledText`, `SettingInlineControl` and `Appearance` tokens — no new widget types.
- No changes to `SettingsSearchIndex` or `SettingsOptionCatalog` (shared logic already correct).

### B. Config repairs

- `services/ConfigBackups.qml`: reset writes a flat empty diff (`{}`) to the user file via a `Process` with `onExited` exit-code check (backup first, success signals only after both operations succeed); use the same completion-aware path for `importBackup`; keep backups of the pre-reset/import user file.
- `scripts/generate-system-config.py` (+ `scripts/settings-option-catalog-overrides.json` if a literal override is cleaner): emit `screenRecord.savePath` so the system tree contains every typed default; regenerate `defaults/system-config.json`; `tests/test_system_config_snapshot.py` asserts the path.
- `modules/common/Config.qml`: back up a corrupt user JSON to `settings-backups/<stamp>-corrupt.json` before falling back to `{}`; clear `suppressUserReload` in `onLoadFailed`; keep legacy migration one-shot.
- `modules/ii/settings/pages/AllSettingsConfig.qml`: read reset defaults from the system JSON/catalog source instead of a second hardcoded list, if the diff is small; otherwise document as follow-up.
- Tests: `tests/shell-tests/tst_config_backups.qml` asserts reset makes merged values equal `defaults/system-config.json`; new functional `tests/test_sync_config_layers.py` case with temp HOME asserts modified user value survives sync and a new system default appears; `test_config_precedence.py` asserts corrupt-file backup and reload-guard paths.

## Testing & visual evidence

- Focused: `QUICKSHELL_TEST_FILES=tst_unified_settings.qml tests/run-shell-tests.sh`, `tst_settings_option_catalog.qml`, `tst_config_backups.qml`, `tst_config_precedence.qml`, plus Python focused tests.
- New hosted assertions in `tst_unified_settings.qml`: query "codec" yields a result row with breadcrumb; option activation sets `GlobalStates.settingsTarget` with raw label/section; "wifi" still selects the page via legacy APIs; keyboard moves within result rows and scrolls them into view; narrow (520px) sidebar still shows rows without clipping.
- Full: `tests/run-python-tests.sh`, `tests/run-shell-tests.sh`, `tests/qml-compile-check.sh`, `tests/functional-coverage.sh`.
- Visual: with the live `qs -c end4-pC` Wayland session, open Settings, type "codec" and capture screenshots with `grim`; compare row layout/contrast against the supplied global-search screenshot, check 520px width, then restore the previous UI state. Save captures outside the repo.

## Open decisions for the user

1. Sidebar layout: unified ranked list (recommended) or a separate "Search results" section above the page list?
2. "Restore user configs to system": reset overrides to shipped system defaults (fix the existing Reset, recommended), or promote the current user values into a *new* system default snapshot, or both?

## Approval

Pending. Implementation (including all tests and visual verification) starts once the two decisions above are confirmed.
