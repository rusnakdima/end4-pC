# Search zone navigation — short design

Date: 2026-12-02

## Intent

Make the global search keyboard-navigable in three zones — field, tabs, results —
with Tab cycling forward and Shift+Tab backward. Arrows only change selection
inside the current zone. The active zone must be visually obvious, using the
Material third color. Also stop showing command results in the All tab, since
Commands has its own tab.

## Goals

- `Tab`: field → tabs → results → field. `Shift+Tab`: the reverse.
- `Left`/`Right` while in the tabs zone change the selected tab.
- `Up`/`Down` while in the results zone move the highlighted result row.
- Arrows never move focus between zones.
- The focused zone draws a `Appearance.colors.colTertiary` border: around the
  search field, around the tab strip, or around the results list.
- All tab drops commands (`categoryCaps.commands = 0`); apps, folders and media
  remain. Links stay off unless `linksInAll` is enabled.
- The old Tab completion moves to `Ctrl+Tab` so it is not lost.

## Non-goals

- No change to Waffle start menu, prefix parsing, result execution or tab order.
- No new settings toggle or translatable strings.
- No change to Enter (activate highlighted result) or Escape (close search).

## Constraints

- `SearchWidget.qml` owns Tab/Enter/arrow handling; `SearchBar.qml` deliberately
  leaves Tab/Enter to the widget. Keep that arrangement.
- `CategoryTabs.qml` is a `RowLayout` with a `Repeater` over `tabIds()`; it needs
  an exposed focus function and a selection-move function.
- Use existing `Appearance.colors.colTertiary` and `Appearance.rounding` tokens.
- Work in place on `main`; stage only files named in the plan.

## Approaches considered

1. **Zone state in `SearchWidget` (chosen).** A `activeZone` string drives focus
   functions and three border overlays; the widget's `Keys.onPressed` owns Tab,
   Shift+Tab, and routes arrows to the appropriate child. One state machine, no
   changes to the engine.
2. **Pure `KeyNavigation` chaining on the three children.** Less code, but arrow
   handling would still move between zones and there is no single place to draw
   the active-zone border.
3. **Engine-owned focus state.** Shared with Waffle, which must stay untouched;
   unnecessary coupling.

Approach 1 was chosen.

## Decisions

- `LauncherSearch.categoryCaps.commands` becomes `0`.
- `SearchWidget`:
  - `property string activeZone: "field"`;
  - `focusField()`, `focusTabs()`, `focusResults()` set activeZone and call
    `forceActiveFocus()` on the respective item;
  - Tab / Shift+Tab cycle zones and accept the event; Ctrl+Tab calls
    `acceptHighlightedResult()` (old Tab completion);
  - Left/Right are delegated to `categoryTabs.moveSelection(delta)` only when
    activeZone is `"tabs"`; Up/Down are delegated to the results list only when
    activeZone is `"results"`; the old input↔list arrow transitions are removed.
- `CategoryTabs`: expose `forceFocus()` and `moveSelection(delta)`; `moveSelection`
  uses `tabIds()` and `LauncherSearch.setActiveCategory()`.
- Border overlays: one transparent `Rectangle` per zone with
  `border.color: Appearance.colors.colTertiary`, `border.width: 2`, matching
  radius, visible only when that zone is active.
- No new translation keys.

## Left to the builder

- Exact border width/radius and whether the overlay sits inside or outside each
  item's bounds.
- Whether Shift+Tab from the field wraps to results (recommended: yes).
- Test shape: static wiring test plus the existing hosted suites.

## Approval

Approved by the user with "go" on 2026-12-02.
