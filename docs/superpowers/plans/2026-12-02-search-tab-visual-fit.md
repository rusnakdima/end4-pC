# Search Tab Visual Fit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop the six search tabs from overlapping when the field is collapsed and make the active-zone highlight subtle.

**Architecture:** CategoryTabs gets fixed-width pills and its own implicit width so the widget is wide enough for six labels; SearchWidget's three border overlays use a thinner, translucent tertiary stroke and the selected pill uses tertiary-container tokens.

**Tech Stack:** Quickshell/QML 6, Python unittest wiring tests, live screenshot check.

**Spec:** `docs/superpowers/specs/2026-12-02-search-tab-visual-fit-design.md`

## Global Constraints

- No new strings, settings, tab-order changes, or Waffle changes.
- Reuse `Appearance` and `ColorUtils` tokens already imported.
- Stage only files named in each task; work in place on `main`.
- `pytest` unavailable; use `python3 -m unittest`.

## Review Focus

- Six tabs fit without label overlap when the field is collapsed — pinned in Task 1 (`test_tabs_have_fixed_width`) and visual check.
- Labels elide inside their pill — pinned in Task 1 (`test_label_is_constrained`).
- Active-zone border is subtle — pinned in Task 2 (`test_border_is_subtle`).
- Selected tab uses tertiary-container, not solid primary — pinned in Task 1 (`test_selected_pill_is_subtle`).

---

### Task 1: Tab strip sizing and selected pill

**Files:**
- Modify: `modules/ii/overview/CategoryTabs.qml`
- Test: `tests/test_search_tab_fit_wiring.py` (new)

**Interfaces:**
- Consumes: `tabIds()`, `Appearance` tokens.
- Produces: fixed-width pills, `implicitWidth` on the strip, constrained label, tertiary-container selected pill.

- [ ] **Step 1: Write the failing test**

`tests/test_search_tab_fit_wiring.py`:
- `test_tabs_have_fixed_width`: source contains `Layout.preferredWidth: 72`, `Layout.fillWidth: false`, and `implicitWidth: root.tabIds().length * 72`.
- `test_label_is_constrained`: source contains `width: parent.width - 12`, `horizontalAlignment: Text.AlignHCenter`, `elide: Text.ElideRight`.
- `test_selected_pill_is_subtle`: source contains `colTertiaryContainer` and `colOnTertiaryContainer`, and no `tab.selected ? Appearance.colors.colPrimary`.

- [ ] **Step 2:** Run `python3 -m unittest tests.test_search_tab_fit_wiring -v` → FAIL on all assertions.

- [ ] **Step 3: Implement**

In `CategoryTabs.qml`: set `implicitWidth` from tab count and spacing; delegate `Layout.fillWidth: false`, `Layout.preferredWidth: 72`, `Layout.alignment: Qt.AlignHCenter`; label `width: parent.width - 12`, centred, elided; selected colours `colTertiaryContainer` / `colOnTertiaryContainer`. Keep mouse clicks and `moveSelection()` unchanged.

- [ ] **Step 4:** Run the same test → PASS (3 tests).

- [ ] **Step 5:** Commit `git add modules/ii/overview/CategoryTabs.qml tests/test_search_tab_fit_wiring.py && git commit -m "style(search): fit tab pills and soften selected tab"`.

---

### Task 2: Subtle zone borders and live check

**Files:**
- Modify: `modules/ii/overview/SearchWidget.qml`
- Test: `tests/test_search_zone_navigation_wiring.py` (extend)

**Interfaces:**
- Consumes: border overlays from the zone-navigation work.
- Produces: `border.width: 1`, `ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)` on all three overlays.

- [ ] **Step 1: Write the failing test**

Add `test_border_is_subtle` to `tests/test_search_zone_navigation_wiring.py`: `WIDGET.count("border.width: 1") == 3` and contains `ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)`.

- [ ] **Step 2:** Run `python3 -m unittest tests.test_search_zone_navigation_wiring -v` → FAIL.

- [ ] **Step 3: Implement**

Replace the three overlays' `border.width: 2` with `1` and their `border.color` with the translucent tertiary expression.

- [ ] **Step 4:** Run the test → PASS.

- [ ] **Step 5:** Run `python3 -m unittest discover -s tests -p 'test_*.py'` → OK; copy both QML files into `~/.config/quickshell/end4-pC`, restart the shell, open search with an empty query, screenshot, and confirm no tab overlap.

- [ ] **Step 6:** Commit with explicit paths.
