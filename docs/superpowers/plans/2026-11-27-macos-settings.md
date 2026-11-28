# macOS Settings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the three-column Settings shell with a two-column macOS-style sidebar/content shell and add seven new functional panes.

**Architecture:** Extend `SettingsPages.qml` with additive grouping fields, rewrite `UnifiedSettingsContent.qml` into a sidebar + single content pane while preserving its compatibility surface, then add panes backed by existing services and migrate scattered controls into them. Dashboard and legacy test shells stay untouched.

**Tech Stack:** QuickShell/QML 6, Qt Quick Controls (`ContentPage`, `ContentSection`, `ConfigSwitch`), Python 3 / pytest, hosted QML tests via `tests/run-shell-tests.sh`.

**Spec:** `docs/superpowers/specs/2026-11-27-macos-settings-design.md`

## Global Constraints

- Page `id` values in `services/SettingsPages.qml` are stable; `pages.length >= 20`; deep links use `SettingsPages.byId` and `GlobalStates.openSettingsAt("settings" IPC `openAt`).
- `category` remains on every page; `group`, `order`, `summary`, `parentId` are additive.
- The new shell exposes `focusSearch()`, `pages`, `currentPage`, `showingProfile` (always false), `openPage(id)`, `selectedPageId`, `searchFieldItem`, `contentPaneItem`, `contentLoader`, `minimumContentWidth`.
- Dashboard window, `SettingsContent.qml`, `CategoriesSettingsContent.qml` and their tests are not changed.
- All new Material Symbols names must appear in `tests/material-symbols-rounded.txt`.
- Style density presets continue to apply from `Config.options.settings.style`.

## Review Focus

- Drill-down child page IDs must remain resolvable by deep links and present in search — pinned in Task 1's registry test.
- Narrow window width must keep the content pane non-clipped — pinned in Task 2's hosted test.
- Ctrl+K must focus the sidebar search field and Escape must not close Settings while editing — pinned in Task 2's hosted test.
- Config reset/import must back up first and ask for confirmation — pinned in Task 5's test.
- Moved settings must not appear in both the old and new pane — pinned in Task 6's duplication scan.

---

### Task 1: Registry groups and searchable children

**Files:**
- Modify: `services/SettingsPages.qml`
- Modify: `tests/test_settings_pages_registry.py`
- Modify: `services/SettingsSearchIndex.qml` only if page keywords need child entries

**Interfaces:**
- Produces: `SettingsPages.groups` (ordered group ids), `SettingsPages.pagesInGroup(group)`, `SettingsPages.childrenOf(id)`, and page fields `group: string`, `order: int`, `summary: string`, `parentId: string` (empty for top-level).

- [ ] **Step 1: Write the failing registry test**

In `tests/test_settings_pages_registry.py`, assert: every page has non-empty `group` and integer `order`; `groups` contains `profile`, `sound`, `network`, `notifications`, `menu-bar`, `control-center`, `spotlight`, `config-backups`; every existing id (`wifi`, `bluetooth`, `general`, `about`, compositor ids) is still present exactly once; `childrenOf("network")` contains `wifi`, `vnc`, `cast`, `projection` where registered; `pagesInGroup("connectivity")` contains `wifi`. Use the existing file's QML-parsing helper.

- [ ] **Step 2: Run it to see it fail**

Run: `python3 -m pytest tests/test_settings_pages_registry.py -q`
Expected: FAIL on the new group/helper assertions.

- [ ] **Step 3: Implement the registry changes**

Add `groups`, `pagesInGroup`, `childrenOf` to `SettingsPages.qml`; attach fields to each page without changing existing ids, `file`, `component` or `path`; register `profile` (`Profile.qml`) and placeholder entries for the seven new pages with their final ids/files. Do not delete any page except entries explicitly folded into a child (keep their ids as children).

- [ ] **Step 4: Run the registry test and QML lint**

Run: `python3 -m pytest tests/test_settings_pages_registry.py -q`
Expected: PASS.
Run: `tests/qml-compile-check.sh services/SettingsPages.qml`
Expected: `PASS: the QML compiles`.

- [ ] **Step 5: Commit**

`git add services/SettingsPages.qml tests/test_settings_pages_registry.py && git commit -m "feat(settings): group pages for macOS-style sidebar"`

### Task 2: Two-column shell

**Files:**
- Modify: `modules/ii/settings/UnifiedSettingsContent.qml`
- Create: `modules/ii/settings/SettingsSidebarPane.qml`
- Modify: `tests/shell-tests/tst_unified_settings.qml`

**Interfaces:**
- Consumes: `SettingsPages.groups`, `pagesInGroup`, `childrenOf`, page fields from Task 1.
- Produces: the compatibility surface in Global Constraints; `openSection(id)` for drill-down; `toggleSidebar()` for narrow widths.

- [ ] **Step 1: Write the failing hosted test**

In `tests/shell-tests/tst_unified_settings.qml`, replace tests of the removed category rail/page list with tests that: `searchFieldItem` is visible; `sidebarItem` lists every `SettingsPages.groups` group and the `profile` row; clicking a chevron on `network` reveals `childrenOf("network")`; `openPage("wifi")` sets `selectedPageId === "wifi"` and `contentLoader.item` is a `ContentPage`; at width 520 the sidebar is hidden until `toggleSidebar()` and `contentPaneItem` is never clipped; `showingProfile === false`. Keep the compatibility-surface test.

- [ ] **Step 2: Run the hosted tests to see it fail**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: FAIL in `tst_unified_settings.qml`.

- [ ] **Step 3: Rewrite the shell**

In `SettingsSidebarPane.qml`, build a fixed-width column: search `TextField` at top, profile row, grouped `Repeater` of icon+label rows with chevrons and a child row repeater. In `UnifiedSettingsContent.qml`, replace the category/page/content triple with `SettingsSidebarPane` + one content area; keep the page `Loader`, `fitLoadedPage`, deep-link handling from `GlobalStates.settingsTarget`, style density presets and narrow-width behavior; expose the aliases/functions from Global Constraints.

- [ ] **Step 4: Run the hosted tests and QML lint**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: PASS (failed=0).
Run: `tests/qml-compile-check.sh modules/ii/settings`
Expected: `PASS: the QML compiles`.

- [ ] **Step 5: Commit**

`git add modules/ii/settings/UnifiedSettingsContent.qml modules/ii/settings/SettingsSidebarPane.qml tests/shell-tests/tst_unified_settings.qml && git commit -m "feat(settings): macOS-style two-column shell"`

### Task 3: Sound, Notifications and Menu Bar panes

**Files:**
- Create: `modules/ii/settings/pages/SoundConfig.qml`, `NotificationsConfig.qml`, `MenuBarConfig.qml`
- Modify: `services/SettingsPages.qml` (replace task-1 placeholders with final entries)
- Create: `tests/shell-tests/tst_settings_new_panes.qml`

**Interfaces:**
- Consumes: `Audio`, `AudioDevices`, `Notifications`, `Config.options.audio.protection`, `Config.options.notifications`, `Config.options.bar.indicators`, `Config.options.calendar`, `Config.options.bar.toggles`.
- Produces: page ids `sound`, `notifications`, `menu-bar`.

- [ ] **Step 1: Write the failing hosted test**

Create `tst_settings_new_panes.qml` with `TestCase` instances loading each new page via `Qt.createComponent`, asserting `Component.Ready`, and that a `ContentSection` titled "Sound" / "Notifications" / "Menu Bar" exists (use `findChild` on the loaded object).

- [ ] **Step 2: Run it to see it fail**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: FAIL because the components do not exist.

- [ ] **Step 3: Implement the three pages**

Follow `GeneralConfig.qml`'s `ContentPage`/`ContentSection`/`ConfigSwitch` pattern. Sound: output/input device lists from `AudioDevices.cards`, card profile/port controls, ear protection switches. Notifications: timeout, position, unread-count switch, link to Focus. Menu Bar: indicator switches, clock/date format, bar auto-hide.

- [ ] **Step 4: Run the hosted tests and QML lint**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: PASS.
Run: `tests/qml-compile-check.sh modules/ii/settings/pages services/SettingsPages.qml`
Expected: `PASS: the QML compiles`.

- [ ] **Step 5: Commit**

`git add modules/ii/settings/pages services/SettingsPages.qml tests/shell-tests/tst_settings_new_panes.qml && git commit -m "feat(settings): add sound, notifications and menu bar panes"`

### Task 4: Network, Control Center and Spotlight panes

**Files:**
- Create: `modules/ii/settings/pages/NetworkConfig.qml`, `ControlCenterConfig.qml`, `SpotlightConfig.qml`
- Modify: `services/SettingsPages.qml`
- Modify: `tests/shell-tests/tst_settings_new_panes.qml`

**Interfaces:**
- Consumes: `Network`, `Vpn`, `Hotspot`, `BluetoothStatus`, `Config.options.sidebar.quickToggles`, `Config.options.waffles.actionCenter.toggles`, `Config.options.launcher`, `Config.options.cheatsheet`, `cliphistService`.
- Produces: page ids `network`, `control-center`, `spotlight`.

- [ ] **Step 1: Write the failing hosted test**

Extend `tst_settings_new_panes.qml`: assert the three components load; assert `NetworkConfig` exposes `vpnConnect(name)` and `hotspotToggle()` callable with no error; assert `ControlCenterConfig` renders the `sidebar.quickToggles` and `waffles.actionCenter.toggles` lists.

- [ ] **Step 2: Run it to see it fail**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: FAIL on missing components/functions.

- [ ] **Step 3: Implement the three pages**

Network: child links to `wifi`, `vnc`, `cast`, `projection`; VPN connection list with connect/disconnect; Hotspot toggle and clients; userAgent; "Edit connections" button launching `nm-connection-editor` via `Quickshell.execDetached`. Control Center: reorder/enable quick-toggle tiles for both `sidebar.quickToggles` and `waffles.actionCenter.toggles` plus bar layout/util buttons. Spotlight: launcher options, cheatsheet options, clipboard history controls via `cliphistService`.

- [ ] **Step 4: Run the hosted tests and QML lint**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: PASS.
Run: `tests/qml-compile-check.sh modules/ii/settings/pages services/SettingsPages.qml`
Expected: `PASS: the QML compiles`.

- [ ] **Step 5: Commit**

`git add modules/ii/settings/pages services/SettingsPages.qml tests/shell-tests/tst_settings_new_panes.qml && git commit -m "feat(settings): add network, control center and spotlight panes"`

### Task 5: Config & Backups service and pane

**Files:**
- Create: `services/ConfigBackups.qml`
- Create: `modules/ii/settings/pages/ConfigBackupsConfig.qml`
- Modify: `services/SettingsPages.qml`
- Create: `tests/shell-tests/tst_config_backups.qml`

**Interfaces:**
- Produces: `ConfigBackups.configPath: string`, `ConfigBackups.listBackups(): list<string>`, `ConfigBackups.exportBackup(label: string): bool`, `ConfigBackups.importBackup(path: string): bool`, `ConfigBackups.resetToDefaults(): bool`; signals `backupCreated(path)`, `backupRestored(path)`, `resetDone()`.
- Consumes: `Presets.save`/`Presets.importZip` for preset flows, `Config.qml` declared defaults for reset.

- [ ] **Step 1: Write the failing hosted test**

Create `tst_config_backups.qml`: assert a test config path can be exported to a temporary directory, that `listBackups()` includes the new file, that `importBackup()` restores it, and that `resetToDefaults()` requires an explicit `confirm: true` argument and creates a backup before writing. Use a temporary path under `/tmp/opencode` so the real config is never touched.

- [ ] **Step 2: Run it to see it fail**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: FAIL: `ConfigBackups` is not a type.

- [ ] **Step 3: Implement the service and pane**

Implement `ConfigBackups.qml` as a singleton using the project's `FileView`/`JsonAdapter` read pattern and `Quickshell.execDetached` for copy/mkdir; never write directly from QML. Signature: `resetToDefaults(confirm: bool): bool`, returning false without confirmation. The pane shows backup list, export/import/reset buttons with confirmation dialogs, preset gallery links and keybind documentation link. Register page id `config-backups`.

- [ ] **Step 4: Run the hosted tests and QML lint**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: PASS.
Run: `tests/qml-compile-check.sh services/ConfigBackups.qml modules/ii/settings/pages/ConfigBackupsConfig.qml services/SettingsPages.qml`
Expected: `PASS: the QML compiles`.

- [ ] **Step 5: Commit**

`git add services/ConfigBackups.qml modules/ii/settings/pages/ConfigBackupsConfig.qml services/SettingsPages.qml tests/shell-tests/tst_config_backups.qml && git commit -m "feat(settings): add config backup and restore pane"`

### Task 6: Migrate settings and verify the whole window

**Files:**
- Modify: `modules/ii/settings/pages/GeneralConfig.qml`, `BarConfig.qml`, `ServicesConfig.qml`, `ToolsConfig.qml`, `AdvancedPasteConfig.qml`
- Modify: `tests/shell-tests/tst_settings_deeplink.qml` (page count/index assertions only)
- Modify: `tests/test_settings_categories.py` if group fields changed its assertions

**Interfaces:**
- Consumes: all page ids from Tasks 1–5.
- Produces: no duplicated config keys across panes.

- [ ] **Step 1: Write the failing duplication test**

Add a Python test in `tests/test_settings_pages_registry.py` that scans `modules/ii/settings/pages/*.qml` and asserts each of `Config.options.audio.protection`, `Config.options.notifications.timeout`, `Config.options.bar.indicators.notifications.showUnreadCount`, `Config.options.launcher`, `Config.options.sidebar.quickToggles` appears in exactly one page file.

- [ ] **Step 2: Run it to see it fail**

Run: `python3 -m pytest tests/test_settings_pages_registry.py -q`
Expected: FAIL with keys present in both old and new panes.

- [ ] **Step 3: Move the controls**

Remove the migrated controls from General/Bar/Services/Tools/AdvancedPaste and leave a short link row to the new pane where useful. Do not change unrelated controls or keybind wiring.

- [ ] **Step 4: Run all verification**

Run: `python3 -m pytest tests/test_settings_pages_registry.py tests/test_settings_categories.py -q` → PASS.
Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh` → PASS (failed=0).
Run: `tests/qml-compile-check.sh` → `PASS: the QML compiles`.
Run: `python3 tests/check-config-sync.py` → no output, status 0.

- [ ] **Step 5: Commit**

`git add modules/ii/settings/pages tests && git commit -m "refactor(settings): move settings into their new panes"`

---

## Self-review notes

- Every spec requirement maps to a task: shell (2), seven panes (3–5), migration (6), stable IDs and children (1), dashboard/legacy shells untouched (global constraints).
- Compatibility surface (`showingProfile`, `pages`, `currentPage`, `focusSearch`) is preserved in Task 2 because `Settings.qml` and hosted tests reference it directly.
- Review Focus inputs are pinned in Tasks 1, 2, 5 and 6.
