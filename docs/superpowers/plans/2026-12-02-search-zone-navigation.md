# Search Zone Navigation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Tab/Shift+Tab cycle field → tabs → results in the global search, keep arrows inside a zone, highlight the active zone with a tertiary-colored border, and remove commands from All.

**Architecture:** `SearchWidget.qml` owns an `activeZone` state and the focus/border logic; `CategoryTabs.qml` exposes focus and selection movement; `LauncherSearch.categoryCaps.commands` becomes 0. Old Tab completion moves to Ctrl+Tab.

**Tech Stack:** Quickshell/QML 6, Python unittest wiring tests, hosted shell tests.

**Spec:** `docs/superpowers/specs/2026-12-02-search-zone-navigation-design.md`

## Global Constraints

- Waffle start menu, prefix parsing, result execution, tab order and Enter/Escape behavior stay unchanged.
- No new settings toggle or translation strings.
- Use `Appearance.colors.colTertiary` and existing `Appearance.rounding` tokens.
- `pytest` is unavailable; run Python tests with `python3 -m unittest`.
- Work in place on `main`; stage only files named in each task.

## Review Focus

- Tab cycles field → tabs → results → field; Shift+Tab reverses — pinned in Task 2 (`test_tab_cycle`).
- Left/Right switch tabs only in the tabs zone; Up/Down only move result selection — pinned in Task 2 (`test_arrows_are_zone_local`).
- The active zone gets a tertiary border — pinned in Task 2 (`test_zone_borders`).
- Ctrl+Tab keeps the old completion — pinned in Task 2 (`test_completion_moved_to_ctrl_tab`).
- All no longer shows Command results — pinned in Task 1 (`test_all_has_no_commands`).

---

### Task 1: Remove commands from All

**Files:**
- Modify: `services/LauncherSearch.qml` (`categoryCaps`)
- Test: `tests/test_all_no_commands_wiring.py` (new)

**Interfaces:**
- Consumes: `LauncherSearch.categoryCaps` object.
- Produces: `categoryCaps.commands === 0`.

- [ ] **Step 1: Write the failing test**

`tests/test_all_no_commands_wiring.py`: `source("services/LauncherSearch.qml")` contains `commands: 0` inside the `categoryCaps` initializer.

- [ ] **Step 2: Run it to verify it fails**

Run: `python3 -m unittest tests.test_all_no_commands_wiring -v`
Expected: FAIL.

- [ ] **Step 3: Change the cap**

In `categoryCaps`, set `commands: 0`. Do not change other caps or `linksInAll` behavior.

- [ ] **Step 4: Run it to verify it passes**

Run: `python3 -m unittest tests.test_all_no_commands_wiring -v`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add services/LauncherSearch.qml tests/test_all_no_commands_wiring.py
git commit -m "feat(search): hide command results in All tab"
```

---

### Task 2: Zone navigation and borders

**Files:**
- Modify: `modules/ii/overview/SearchWidget.qml`
- Modify: `modules/ii/overview/CategoryTabs.qml`
- Test: `tests/test_search_zone_navigation_wiring.py` (new)

**Interfaces:**
- Consumes: `LauncherSearch.activeCategory`, `setActiveCategory`, `acceptHighlightedResult` (existing).
- Produces: `SearchWidget.activeZone: string`, `focusField/focusTabs/focusResults`, `CategoryTabs.forceFocus()` and `moveSelection(delta: int)`.

- [ ] **Step 1: Write the failing test**

`tests/test_search_zone_navigation_wiring.py` from the two QML sources:
- `test_tab_cycle`: `SearchWidget.qml` contains `Qt.Key_Tab`, `event.modifiers & Qt.ShiftModifier`, `focusField()`, `focusTabs()`, `focusResults()`.
- `test_arrows_are_zone_local`: `SearchWidget.qml` contains `activeZone === "tabs"` and `activeZone === "results"`; `CategoryTabs.qml` contains `moveSelection(delta)`.
- `test_zone_borders`: both sources together contain three `border.color: Appearance.colors.colTertiary` declarations.
- `test_completion_moved_to_ctrl_tab`: `SearchWidget.qml` contains `Qt.ControlModifier` and `acceptHighlightedResult()` in the Tab branch.
- `test_no_input_list_arrow_jump`: `SearchWidget.qml` no longer contains `Qt.Key_Down && searchBar.searchInput.activeFocus`.

- [ ] **Step 2: Run it to verify it fails**

Run: `python3 -m unittest tests.test_search_zone_navigation_wiring -v`
Expected: FAIL on all five assertions.

- [ ] **Step 3: Implement focus and borders**

In `SearchWidget.qml`:
- add `property string activeZone: "field"` and `readonly property color zoneBorder: Appearance.colors.colTertiary`;
- add `focusField()`, `focusTabs()`, `focusResults()` setting `activeZone` and forcing focus;
- replace the existing Tab branch: with Shift+Tab cycle backward, plain Tab cycle forward, with Ctrl+Tab call `acceptHighlightedResult()` instead;
- Left/Right handlers call `categoryTabs.moveSelection(delta)` only when `activeZone === "tabs"`; Up/Down handlers forward to `appResults` only when `activeZone === "results"`; remove the old input↔list Up/Down transitions;
- add three transparent border `Rectangle` overlays (field, tabs, results), each `border.color: zoneBorder`, `border.width: 2`, radius from the target, visible only for its zone.

In `CategoryTabs.qml`: add `function forceFocus() { forceActiveFocus() }` and `function moveSelection(delta)`, which uses `tabIds()` and `LauncherSearch.setActiveCategory()` to move the current selection with wrap-around; keep mouse clicks working.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m unittest tests.test_search_zone_navigation_wiring -v`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/ii/overview/SearchWidget.qml modules/ii/overview/CategoryTabs.qml tests/test_search_zone_navigation_wiring.py
git commit -m "feat(search): cycle focus zones with Tab and mark active zone"
```

---

### Task 3: Verification and live test

- [ ] **Step 1:** `python3 -m unittest discover -s tests -p 'test_*.py'` → OK.
- [ ] **Step 2:** `bash tests/run-shell-tests.sh` → only the known pre-existing `tst_unified_settings` failure may remain.
- [ ] **Step 3:** Copy changed QML into `~/.config/quickshell/end4-pC`, restart `qs -c end4-pC`, open search, type `png`, verify All has no Command rows, Tab cycles and borders change, and take screenshots.
- [ ] **Step 4:** Commit verification fixes with explicit paths only.
