# Semantic Surface Tokens Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every Settings/UI surface follow the theme's transparency rules by replacing hardcoded opaque fills with named semantic surface tokens derived from `Appearance.backgroundTransparency` / `contentTransparency`.

**Architecture:** Add a small set of semantic surface tokens to `Appearance.colors` (`colSurfaceWindow`, `colSurfacePane`, `colSurfaceCard`, `colSurfacePopup`, `colSurfaceDialog`, each with Hover companions) that alias the existing translucency-aware `colLayer*` tokens. Migrate all surface-role fills repo-wide to those tokens, turn `colUiPopupBackground` into a translucent alias, invert the tests that currently require opacity, and add a static guard against opaque surface fills.

**Tech Stack:** QuickShell / QML (QtQuick), Python `unittest` static checks, hosted QML tests.

**Spec:** `docs/superpowers/specs/2026-12-02-semantic-surface-tokens-design.md` (approved in conversation; the full design is recorded in the session transcript and summarized in this plan).

## Global Constraints

- Repo: `/mnt/Other/THEMES/end4-pC`, branch `main`.
- Do not touch unrelated user edits in `install.sh`, `sync.sh`, `scripts/sddm/`, or SDDM tests.
- Deploy through targeted file copy plus `qs -c end4-pC ipc call wallpapers reloadShell`; do not run the user-modified `sync.sh`.
- Hosted QML tests require `XDG_CURRENT_DESKTOP=Hyprland` and `XDG_SESSION_DESKTOP=hyprland`.
- Pre-existing unrelated `tst_translation.qml` failure stays reported, not fixed.
- All colors come from `Appearance` tokens; do not introduce new hex values.
- Transparency-off must remain visually solid: `contentTransparency` is not gated by `enable`, but an opaque window composites the alpha into a solid blended color. Do not change the transparency math in `Appearance.qml` except adding aliases.

## Review Focus

- Transparency disabled: window, panes, cards and popups must still look solid. → Task 2 hosted test asserts window/pane/card alpha is 1 when transparency is off.
- Automatic mode (`contentTransparency` 0.9): cards and popups sit at ~0.1 alpha and must track the setting. → Task 1 hosted test asserts `colSurfaceCard.a === 1 - Appearance.contentTransparency`.
- Non-surface M3 uses (glyph fills in `BatteryGlyph.qml`) must stay opaque. → Task 5 guard scopes to surface-role properties only.
- `colUiPopupBackground` name is referenced by `tests/test_preview_size.sh`; keep the name and change its derivation. → Task 3 static check keeps the token name in `PeekPanel.qml`.
- Existing opacity tests must be inverted rather than deleted, so coverage is not lost. → Task 2 rewrites both `test_settings_audit_fixes.py` opacity tests and the hosted pane test.

---

### Task 1: Semantic surface tokens

**Files:**
- Modify: `modules/common/Appearance.qml:128-222` (`colors: QtObject`)
- Test: `tests/shell-tests/tst_surface_tokens.qml` (new), `tests/shell-tests/shell.qml` (register)

**Interfaces:**
- Consumes: existing `colors.colUiBackground`, `colLayer1`/`colLayer1Hover`, `colLayer2`/`colLayer2Hover`, `colLayer3`/`colLayer3Hover`, `colLayer4`/`colLayer4Hover`, `Appearance.contentTransparency`.
- Produces: `Appearance.colors.colSurfaceWindow`, `colSurfacePane`, `colSurfacePaneHover`, `colSurfaceCard`, `colSurfaceCardHover`, `colSurfacePopup`, `colSurfacePopupHover`, `colSurfaceDialog`, `colSurfaceDialogHover`. Later tasks consume these exact names.

- [ ] **Step 1: Write the failing hosted test**

Create `tests/shell-tests/tst_surface_tokens.qml` following the existing `tst_colors.qml` harness style. Assert:
  - `compare(Appearance.colors.colSurfaceWindow, Appearance.colors.colUiBackground)`
  - `compare(Appearance.colors.colSurfacePane, Appearance.colors.colLayer1)` and likewise for each Hover/Card/Popup/Dialog alias.
  - `verify(Math.abs(Appearance.colors.colSurfaceCard.a - (1 - Appearance.contentTransparency)) < 0.001)`
Register it in `tests/shell-tests/shell.qml` next to `tst_colors.qml`.

- [ ] **Step 2: Run the test and confirm it fails**

Run: `XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_DESKTOP=hyprland qs -c end4-pC test shell-tests/tst_surface_tokens.qml` (use the repo's documented hosted-test invocation if different).
Expected: FAIL — undefined `colSurface*`.

- [ ] **Step 3: Add the aliases in `Appearance.qml`**

Inside `colors: QtObject`, after the layer definitions, add the nine aliases exactly as named in Interfaces, each `property color <name>: <existing token>`. Change `colUiPopupBackground` (currently `Config?.options.appearance.uiBackground === "oled" ? "#000000" : colLayer1Base`) to `colSurfacePopup`.

- [ ] **Step 4: Run the test and QML compile check**

Run the hosted test and `bash tests/qml-compile-check.sh`.
Expected: PASS; compile check clean.

- [ ] **Step 5: Commit**

`git commit -m "feat(appearance): add semantic surface colour tokens"`

---

### Task 2: Settings shell and shared settings widgets

**Files:**
- Modify: `modules/ii/settings/UnifiedSettingsContent.qml:177,217`; `modules/common/widgets/ContentSection.qml:100-109`; `modules/ii/settings/SettingsSidebarPane.qml:50`; `modules/common/widgets/AboutCard.qml:14`; `modules/common/widgets/GroupedList.qml:10`; `modules/ii/settings/pages/About.qml:31`; `modules/ii/settings/SettingsSearchPane.qml:36,112-120`
- Test: `tests/test_settings_audit_fixes.py:287,989`; `tests/shell-tests/tst_unified_settings.qml:231`

**Interfaces:**
- Consumes: Task 1's semantic tokens.

- [ ] **Step 1: Invert the opacity tests first**

In `tests/test_settings_audit_fixes.py`:
  - `test_cards_use_opaque_surface` → assert `AboutCard.qml` uses `cardBgColor: Appearance.colors.colSurfaceCard`, `GroupedList.qml` uses `bgcolor: Appearance.colors.colSurfaceCard`, and `About.qml` uses `color: Appearance.colors.colSurfacePane`.
  - `test_content_section_cards_are_opaque` → rename to `test_content_section_cards_use_semantic_surface`; assert the fill block contains `Appearance.colors.colSurfaceCard` and `Appearance.colors.colSurfaceCardHover`, and does **not** contain `Base` or `ColorUtils.transparentize`.
In `tests/shell-tests/tst_unified_settings.qml`: rename `test_content_pane_is_opaque_and_themed` to `test_content_pane_follows_surface_token`; assert `String(pane.color) === String(Appearance.colors.colSurfaceWindow)` and, with transparency enabled, `pane.color.a < 1`.

- [ ] **Step 2: Run the tests and confirm they fail**

Run: `python3 -m unittest tests.test_settings_audit_fixes -v` and the hosted `tst_unified_settings.qml`.
Expected: FAIL on the new assertions.

- [ ] **Step 3: Migrate the call sites**

Apply exactly these replacements:
  - `UnifiedSettingsContent.qml`: sidebar `colLayer1Base` → `colSurfacePane`; content pane `colLayer0Base` → `colSurfaceWindow`.
  - `ContentSection.qml`: card fill `colLayer2Base` → `colSurfaceCardHover`, `colLayer1Base` → `colSurfaceCard`; delete the "must stay opaque" comment.
  - `SettingsSidebarPane.qml`, `pages/About.qml`: `colLayer1Base` → `colSurfacePane`.
  - `AboutCard.qml`, `GroupedList.qml`: `colLayer1Base` → `colSurfaceCard`.
  - `SettingsSearchPane.qml`: pane `colUiPopupBackground` → `colSurfacePopup`; result row `m3surfaceContainerHigh` → `colSurfacePopup`; remove the "Opaque on purpose" comments.

- [ ] **Step 4: Run the tests and compile check**

Run the Python tests, hosted `tst_unified_settings.qml`, and `bash tests/qml-compile-check.sh`.
Expected: PASS, with only the pre-existing `tst_translation.qml` failure elsewhere.

- [ ] **Step 5: Commit**

`git commit -m "fix(settings): follow translucency rules on all surfaces"`

---

### Task 3: Popups, dialogs and menus

**Files:** `modules/ii/peek/PeekPanel.qml:150`; `modules/ii/imagePreview/ImagePreviewPanel.qml:70`; `modules/ii/advancedPaste/AdvancedPastePanel.qml:188`; `modules/common/widgets/StyledTextEditMenu.qml:65`; `modules/ii/bar/AvatarPopup.qml:188,357`; `modules/common/widgets/StyledPopup.qml:313`; `modules/common/widgets/WindowDialog.qml:56`; `modules/common/widgets/StyledComboBox.qml:206`; `modules/common/widgets/SelectionDialog.qml:35`; `modules/common/widgets/PresetPopup.qml:24`; `modules/common/widgets/StreamDeviceSelector.qml:441`; `modules/ii/sidebarRight/todo/TodoWidget.qml:182`; `modules/ii/bar/HyprlandXkbMenu.qml:57`; `modules/ii/bar/BluetoothPopup.qml:40`; `modules/ii/settings/pages/DefaultAppsConfig.qml:467`; `modules/ii/settings/DashboardHomePage.qml:1368`
- Test: `tests/test_preview_size.sh`, new static assertion in `tests/test_settings_audit_fixes.py`

**Interfaces:** Consumes `colSurfacePopup`, `colSurfaceDialog`, `colSurfaceCard`.

- [ ] **Step 1: Add a static test enumerating the migration**

Add `test_popup_surfaces_use_semantic_tokens` to `tests/test_settings_audit_fixes.py`: for each file/line above, read the file and assert its surface assignment uses one of the semantic tokens and contains no `m3surfaceContainer`, `colLayer*Base`, or `colUiPopupBackground`. Keep `PeekPanel.qml`'s `colUiPopupBackground` string check untouched in `tests/test_preview_size.sh` — that test now verifies the translucent alias through the unchanged token name.

- [ ] **Step 2: Run the test and confirm failure**

Run: `python3 -m unittest tests.test_settings_audit_fixes -v`
Expected: FAIL listing the unmigrated files.

- [ ] **Step 3: Migrate fills**

Replace raw opaque surface fills as follows: `colUiPopupBackground` → `colSurfacePopup`; `m3colors.m3surfaceContainerHigh` → `colSurfacePopup` for menus/combo/search popups and → `colSurfaceCard` for stat/card backgrounds; `m3colors.m3surfaceContainerHighest` → `colSurfaceDialog`; `colLayer2Base` → `colSurfacePopup`. Keep icon and glyph colours unchanged.

- [ ] **Step 4: Run tests and compile check**

Run: `python3 -m unittest tests.test_settings_audit_fixes -v`, `bash tests/test_preview_size.sh`, `bash tests/qml-compile-check.sh`.
Expected: PASS.

- [ ] **Step 5: Commit**

`git commit -m "style(ui): migrate popups and dialogs to semantic surfaces"`

---

### Task 4: Overlays, toolbars and utilities

**Files:** `modules/ii/overlay/OverlayBackground.qml:7`; `modules/ii/overlay/OverlayTaskbar.qml:20`; `modules/common/widgets/Toolbar.qml:19`; `modules/ii/sidebarLeft/SidebarPlayerControl.qml:575`; `modules/ii/sidebarLeft/anime/BooruImage.qml:127`; `modules/ii/settings/DashboardGroupRail.qml:112`; `modules/ii/windowSwitcher/WindowSwitcherCard.qml:57,92`; `modules/ii/utilities/ScreenRuler.qml:497,563`
- Test: new static assertion in `tests/test_settings_audit_fixes.py`

**Interfaces:** Consumes `colSurfacePane`, `colSurfaceCard`, `colSurfacePopup`, `colSurfaceDialog`.

- [ ] **Step 1: Write a failing static test**

Add `test_overlay_surfaces_use_semantic_tokens` asserting the eight files' surface fills use semantic tokens and no `m3colors.m3surface*` or `colLayer*Base`. Explicitly assert `BatteryGlyph.qml` still contains `m3colors.m3surface` (glyph fill is not a surface).

- [ ] **Step 2: Run it and confirm failure**

Run: `python3 -m unittest tests.test_settings_audit_fixes -v` → FAIL on the eight files.

- [ ] **Step 3: Migrate fills**

`m3colors.m3surfaceContainer` → `colSurfacePane` for toolbar/taskbar/overlay structural fills, → `colSurfaceCard` for player/tool cards; `m3colors.m3surfaceContainerHigh` → `colSurfacePopup` for the window-switcher card and → `colSurfaceDialog` for its inner highlight; `colLayer2Base` → `colSurfacePopup`; `colLayer4Base` → `colSurfaceDialog`. Do not change `BatteryGlyph.qml`.

- [ ] **Step 4: Run tests and compile check**

Run: the Python suite, `bash tests/qml-compile-check.sh`.
Expected: PASS.

- [ ] **Step 5: Commit**

`git commit -m "style(ui): migrate overlays and utilities to semantic surfaces"`

---

### Task 5: Guard and full verification

**Files:**
- Modify: `tests/test_settings_audit_fixes.py` (add guard)
- Test: existing suites

**Interfaces:** Consumes all migrated files.

- [ ] **Step 1: Write the failing guard test**

Add `test_no_opaque_surface_fills`: scan every `modules/**/*.qml`, extract assignments to `color`, `colBackground`, `colBackgroundHover`, `cardBgColor`, `bgcolor` whose value begins with `Appearance.colors.colLayer` and ends in `Base`, or `Appearance.m3colors.m3surface`. Fail on any hit, reporting file and line. Keep the check scoped to those properties so `solveOverlayColor` inputs and gradient stops are unaffected.

- [ ] **Step 2: Run the full Python suite and confirm no failures beyond the new guard**

Run: `python3 -m unittest discover -s tests -p 'test_*.py'`
Expected: PASS (the guard should already pass if Tasks 1-4 were complete; if it fails, fix the reported call site before continuing).

- [ ] **Step 3: Run every verification command**

Run:
  - `bash tests/qml-compile-check.sh`
  - `XDG_CURRENT_DESKTOP=Hyprland XDG_SESSION_DESKTOP=hyprland qs -c end4-pC test` (hosted suite; only pre-existing `tst_translation.qml` failure allowed)
  - `bash tests/functional-coverage.sh` (no new unmapped areas)
  - `git status --short` (confirm only intended files changed)

- [ ] **Step 4: Visual smoke check**

Deploy with targeted copy + `qs -c end4-pC ipc call wallpapers reloadShell`. Open Settings with transparency off (solid), on (translucent panes/cards), and Automatic (strong translucency); open the search popup and a dialog to confirm they follow. Do not run `sync.sh`.

- [ ] **Step 5: Commit**

`git commit -m "test(ui): guard against opaque surface fills"`
