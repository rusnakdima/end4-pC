# Settings Content Restore & GUI Coverage Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restore the interactive bar-layout editor and other settings controls lost in the 2026-11-29 Settings redesign, rebalance pane placement, and add a schema-driven GUI for config options that still require manual `config.json` editing.

**Architecture:** Work in four sequential, independently verifiable tasks. Task 1 re-uses the surviving `modules/common/widgets/LayoutSection.qml` component inside `BarConfig.qml` while keeping the preset selector that an existing test pins. Task 2 adds missing controls to their canonical pane owners. Task 3 changes only sidebar group membership and page grouping, never page IDs. Task 4 adds a generated config catalog service plus an "All settings" pane built from `SettingsQuickControls` option accessors.

**Tech Stack:** QuickShell / Qt Quick 6, `ContentPage`/`ContentSection`/`ConfigSwitch`/`ConfigSpinBox`, Python `unittest` (`tests/test_*.py`), hosted QML tests (`tests/run-shell-tests.sh`), `tests/qml-compile-check.sh`.

**Spec:** `docs/superpowers/specs/2026-11-27-macos-settings-design.md`, `docs/superpowers/specs/2026-11-27-settings-unified-layout-design.md`, plus the user-approved decisions recorded in this plan.

## Intent and user decisions

1. The user's concrete blocker: the bar layout editor (add/remove/reorder widgets) disappeared; only fixed presets remain. Restore full editing.
2. Keep every page `id`, `SettingsPages.byId` deep links, the compatibility shells `SettingsContent.qml` / `CategoriesSettingsContent.qml`, and the Dashboard window unchanged.
3. No duplicate control ownership: a config key must appear in exactly one pane.
4. Manual `config.json` editing should no longer be needed for user-facing options.

## Global Constraints

- Repo: `/mnt/Other/THEMES/end4-pC`, branch `main`. Do not touch unrelated user edits (`tests/shell-tests/state/generated-commands.json`, `forge-control-center/`, the untracked spec/state files).
- Deploy is out of scope for these tasks; do not run the user-modified `sync.sh`.
- `tests/test_settings_audit_fixes.py::test_bar_layout_section_binds_real_config` requires exactly one "Bar layout" `ContentSection` in `BarConfig.qml`, containing `currentBarLayoutPreset()` and `applyBarLayoutPreset(newValue)`.
- `tests/test_settings_panes_canonical.py` forbids duplicate section titles inside one pane and pins `BarConfig.qml` as the owner of "Bar layout".
- All Material Symbol names used by new controls must appear in `tests/material-symbols-rounded.txt`.
- Hosted QML tests need `XDG_CURRENT_DESKTOP=Hyprland` and `XDG_SESSION_DESKTOP=hyprland`.

## Review Focus

- Narrow windows: restored bar-layout chips and config rows must not clip the content pane — pinned in Task 1's hosted check at 1200/900/520 px.
- Right-click navigation from a widget chip must reach the new owner pane (`leftSidebarButton` → `quick`, `utilButtons` → `tools`) — pinned by reading `openWidgetSettings` in Task 1.
- Restored controls must not duplicate an existing key in another pane — pinned by Task 2's duplication test.
- Presets must still work after the editor returns (no two competing owners of the three layout lists) — pinned by the existing audit test in Task 1.
- The generated config pane must hide internal keys (`readWriteDelay`, `blockWrites`, `nextId`) and back up config before any bulk reset — pinned in Task 4's tests.

---

### Task 1: Restore the interactive bar layout editor

**Files:**
- Modify: `modules/ii/settings/pages/BarConfig.qml` (the single "Bar layout" `ContentSection`, currently ~line 813)
- Test: `tests/test_settings_audit_fixes.py`

**Interfaces:**
- Consumes: `LayoutSection.qml` properties `sectionTitle`, `layout`, `availableWidgets`, `getWidgetName`, signal `widgetContextRequested`, callback `onUpdate`; `BarConfig` helpers `availableFor()`, `getWidgetName()`, `openWidgetSettings()`; `barOptions.layouts.{leftLayout,middleLayout,rightLayout}`.
- Produces: three editable lanes; no change to page IDs or tests' preset surface.

- [ ] **Step 1: Write the failing test**

Add `test_bar_layout_editor_restored` to `tests/test_settings_audit_fixes.py`. Assert that `BarConfig.qml` contains exactly three `LayoutSection {` blocks; that each of `barOptions.layouts.leftLayout`, `.middleLayout`, `.rightLayout` appears as a `layout:` binding; and that `onWidgetContextRequested: id => page.openWidgetSettings(id)` appears three times. Keep the existing `test_bar_layout_section_binds_real_config` unchanged.

- [ ] **Step 2: Run it to see it fail**

Run: `python3 -m unittest tests.test_settings_audit_fixes.TestSettingsAuditFixes.test_bar_layout_editor_restored -v` (adapt the class name to the file's actual class).
Expected: FAIL — zero `LayoutSection` blocks.

- [ ] **Step 3: Implement the editor**

In the existing "Bar layout" `ContentSection`, keep the preset `ConfigSelectionArray` row, then add a `GroupedList` holding three `LayoutSection` blocks bound to left/middle/right layouts with `availableWidgets: page.availableFor("<lane>")`, `getWidgetName: page.getWidgetName`, `onUpdate` writing the matching lane, and `onWidgetContextRequested: id => page.openWidgetSettings(id)`. Use the old hints ("Right-click a widget to open its settings") and `MaterialShape.Shape.Cookie6Sided`. Do not delete or rename the preset functions.

- [ ] **Step 4: Run tests and compile check**

Run: `python3 -m unittest discover -s tests -p 'test_*.py'`
Expected: PASS.
Run: `tests/qml-compile-check.sh modules/ii/settings/pages/BarConfig.qml modules/common/widgets/LayoutSection.qml`
Expected: `PASS: the QML compiles`.
Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh`
Expected: failed=0.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/settings/pages/BarConfig.qml tests/test_settings_audit_fixes.py
git commit -m "fix(settings): restore interactive bar layout editor"
```

### Task 2: Restore missing controls to their canonical panes

**Files:**
- Modify: `modules/ii/settings/pages/SpotlightConfig.qml` (Cheatsheet + Prefixes sections)
- Modify: `modules/ii/settings/pages/ServicesConfig.qml` (Weather section)
- Modify: `modules/ii/settings/pages/BarConfig.qml` (Workspaces section)
- Test: `tests/test_settings_audit_fixes.py`

**Interfaces:**
- Consumes: `Config.options.bar.workspaces.monochromeIcons` (used by `modules/ii/bar/Workspaces.qml:284`); `Config.options.cheatsheet.superKey`, `.fontSize.key`, `.fontSize.comment` (used by `CheatsheetKeybindsCategory.qml`); `Config.options.search.prefix.math` (used by `SearchBar.qml`, `LauncherSearch.qml`).
- Produces: one GUI control per key, in exactly one pane.

- [ ] **Step 1: Write the failing test**

Add `test_restored_option_controls_are_owned_once`: for each `(page_file, key)` pair below, assert the key string appears in that page and in no other page under `modules/ii/settings/pages/`:
`("SpotlightConfig.qml", "cheatsheet.superKey")`, `("SpotlightConfig.qml", "fontSize." + "key")`, `("SpotlightConfig.qml", "fontSize.comment")`, `("SpotlightConfig.qml", "search.prefix.math")`, `("ServicesConfig.qml", "bar.weather.enableGPS")` (already owned; regression guard), `("BarConfig.qml", "bar.workspaces.monochromeIcons")`.

- [ ] **Step 2: Run it to see it fail**

Run the single new test.
Expected: FAIL on the four restored keys.

- [ ] **Step 3: Implement the controls**

- `SpotlightConfig.qml` Cheatsheet section: add `ConfigTextArea` for "Super key" bound to `Config.options.cheatsheet.superKey`, and two `ConfigSpinBox` controls (0 = auto, 0–32) for key/comment font size bound to `Config.options.cheatsheet.fontSize.key` and `.comment`.
- `SpotlightConfig.qml` Prefixes section: add a `ConfigTextArea` for "Math prefix" bound to `Config.options.search.prefix.math`.
- `BarConfig.qml` Workspaces section: add a `ConfigSwitch` "Monochrome workspace icons" bound to `Config.options.bar.workspaces.monochromeIcons`.
- Do not add a new `ContentSection` title (avoids duplicate-title test).

- [ ] **Step 4: Run tests and compile check**

As in Task 1 Step 4.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/settings/pages tests/test_settings_audit_fixes.py
git commit -m "fix(settings): restore missing bar, cheatsheet and search controls"
```

### Task 3: Rebalance sidebar groups

**Files:**
- Modify: `services/SettingsPages.qml` (page `group` fields only)
- Modify: `modules/ii/settings/SettingsSidebarPane.qml` (`navSections`)
- Test: `tests/test_settings_pages_registry.py`, `tests/test_settings_panes_canonical.py`

**Interfaces:**
- Consumes: `SettingsPages.groups`, `pagesInGroup`, `childrenOf`; `navSections[].groups`.
- Produces: same page IDs and `category` values; new section `shell-dock`.

- [ ] **Step 1: Write failing registry assertions**

In `tests/test_settings_pages_registry.py`, assert: `groups` contains `shell-dock`; `pagesInGroup("shell-dock")` contains `bar`, `menu-bar`, `control-center`; `pagesInGroup("connectivity")` no longer contains `sound` or `notifications`; `pagesInGroup("general")` contains `sound` and `notifications`.

- [ ] **Step 2: Run it to see it fail**

Expected: FAIL on the new group.

- [ ] **Step 3: Implement the regroup**

- `SettingsPages.qml`: add `shell-dock` to `groups`; change `group` of `bar` and `menu-bar` from `menu-bar` to `shell-dock`, `control-center` from `control-center` to `shell-dock`, `quick` from `appearance` to `shell-dock`, `sound` and `notifications` to `general`. Keep every `id`, `file`, `component`, `path`, and `category`.
- `SettingsSidebarPane.qml`: replace the `appearance`/`desktop` sections with `Display & Appearance` groups `["appearance", "displays"]` and a new `Shell & Dock` section with groups `["shell-dock", "desktop"]`. Remove `sound`/`notifications` from Connectivity, add them to System.

- [ ] **Step 4: Run tests and compile check**

As in Task 1 Step 4, plus `python3 -m pytest tests/test_settings_pages_registry.py tests/test_settings_categories.py -q`.

- [ ] **Step 5: Commit**

```bash
git add services/SettingsPages.qml modules/ii/settings/SettingsSidebarPane.qml tests
git commit -m "refactor(settings): rebalance sidebar groups"
```

### Task 4: Schema-driven "All settings" pane

**Files:**
- Create: `services/ConfigOptionCatalog.qml` (singleton)
- Create: `modules/ii/settings/pages/AllSettingsConfig.qml`
- Modify: `services/SettingsPages.qml` (register page id `all-settings`, group `general`, order 19)
- Test: `tests/shell-tests/tst_all_settings.qml`, `tests/test_settings_pages_registry.py`

**Interfaces:**
- Consumes: `SettingsQuickControls.optionSwitch/optionSpin/optionSlider/optionSelect` (path-based accessors), `ConfigBackups.exportBackup(label)` for bulk reset safety, `ContentPage`/`ContentSection`, `Appearance` tokens.
- Produces: `ConfigOptionCatalog.hiddenPaths` (list of dotted paths), `ConfigOptionCatalog.catalog` (list of `{path, label, section, type, from, to, options}`), page id `all-settings`.

- [ ] **Step 1: Write failing tests**

`tests/shell-tests/tst_all_settings.qml`: the page loads as `Component.Ready`; it renders `ContentSection` rows for uncatalogued user-facing options (spot-check `background.widgets.clock.enable`, `search.prefix.math`, `bar.workspaces.monochromeIcons`); changing a switch writes through `Config.options`; no control exists for `blockWrites` or `readWriteDelay`. Python registry test: `all-settings` is present exactly once.

- [ ] **Step 2: Run them to see them fail**

Expected: FAIL — page/catalog do not exist.

- [ ] **Step 3: Implement catalog and pane**

Generate the catalog from a curated list of dotted paths (one entry per user-facing option, deduplicated against the existing pane controls), grouped by section. Reuse `SettingsQuickControls.optionAccessors(path)` for get/set so writes follow the existing debounced `Config` path. Expose `hiddenPaths` for internal keys. The pane renders each entry with the matching `Config*` control and offers "Reset this option" that calls `ConfigBackups.exportBackup("before-reset")` first.

- [ ] **Step 4: Run full verification**

Run: `SHELL_TEST_TIMEOUT_SECONDS=90 tests/run-shell-tests.sh` → failed=0.
Run: `tests/qml-compile-check.sh` → PASS.
Run: `python3 -m unittest discover -s tests -p 'test_*.py'` → PASS.

- [ ] **Step 5: Commit**

```bash
git add services/ConfigOptionCatalog.qml modules/ii/settings/pages/AllSettingsConfig.qml services/SettingsPages.qml tests
git commit -m "feat(settings): add schema-driven all-settings pane"
```

### Task 5: Route quick-panel network details into Settings

**Files:**
- Modify: `modules/ii/sidebarRight/wifiNetworks/WifiDialog.qml`
- Modify: `modules/ii/sidebarRight/bluetoothDevices/BluetoothDialog.qml`
- Modify: `modules/ii/settings/pages/NetworkConfig.qml`
- Test: `tests/test_settings_audit_fixes.py`

**Interfaces:**
- Consumes: `GlobalStates.openSettingsAt(pageId, label, section, subsection)`; `GlobalStates.sidebarRightOpen`; existing `wifi` / `bluetooth` page IDs; `Network` nmcli service; `BluetoothStatus` action service.
- Produces: no external `nm-connection-editor` / `blueman-manager` launch from the network quick panel or Settings.

- [ ] **Step 1: Write the failing test**

Add `test_network_management_stays_in_settings` to `tests/test_settings_audit_fixes.py`: the two dialog files must contain `GlobalStates.openSettingsAt("wifi"` and `GlobalStates.openSettingsAt("bluetooth"`; neither may contain `Quickshell.execDetached`; `NetworkConfig.qml` must not contain `nm-connection-editor`.

- [ ] **Step 2: Run it to see it fail**

Expected: FAIL — dialogs launch external apps.

- [ ] **Step 3: Implement the routing**

Replace the Details `onClicked` bodies with `GlobalStates.openSettingsAt("wifi"|"bluetooth", "", "", "")` followed by `GlobalStates.sidebarRightOpen = false`. Remove the `Edit connections…` button from `NetworkConfig.qml` (the Wi-Fi child row already reaches the same nmcli-backed controls); leave a short hint row pointing there if the pane looks bare.

- [ ] **Step 4: Run tests**

Run: `python3 tests/test_settings_audit_fixes.py` and `python3 -m unittest discover -s tests -p 'test_*.py'`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/sidebarRight/wifiNetworks/WifiDialog.qml modules/ii/sidebarRight/bluetoothDevices/BluetoothDialog.qml modules/ii/settings/pages/NetworkConfig.qml tests/test_settings_audit_fixes.py
git commit -m "fix(settings): open network details inside Settings"
```

---

## Self-review

- Every user decision from the conversation maps to a task: bar editor (1), lost controls (2), pane placement (3), full GUI config management (4).
- Page IDs and deep links are untouched; tests pin the preset surface and canonical ownership.
- No task changes Dashboard or the legacy compatibility shells.
- Internal keys are explicitly excluded from the generated pane; bulk reset backs up first.
