# Window search in the pinned window switcher

Date: 2026-12-14
Status: proposed
Component: `modules/ii/windowSwitcher/WindowSwitcher.qml`

## Intent

When the Alt+Tab deck is pinned (Ctrl+Alt+Tab, or Ctrl+Alt+` for Overview
Windows), show a search field inside the deck. Typing narrows the window cards
by application name; Enter focuses the selected window and closes the deck.
The unpinned hold-Alt deck keeps today's behaviour.

## Why

The deck fan shows at most two neighbours per side, so reaching a known window
is a linear Tab walk. A search field turns the pinned overview into a picker.

## Goals

- The search field appears when the deck is pinned and takes keyboard focus.
- Typing filters cards case-insensitively by app name (window class) first,
  then window title as a secondary match, preserving Hyprland MRU order inside
  each group.
- The highlight snaps to the first match; arrows and the wheel keep navigating
  the filtered set; Enter commits the highlighted card and closes.
- Esc clears a non-empty query first; a second Esc closes the deck.
- Works in list and grid views; mouse click, drag and hover behaviour is
  unchanged; an empty result set shows a "no matching windows" caption.

## Non-goals

- No search in the unpinned hold-Alt deck: Alt+letter is a compositor chord and
  would fight typing.
- No change to the full-screen SUPER+Tab Overview or its launcher search.
- No new config option; the field is part of the pinned experience.

## Anti-goals (what failure would look like)

- The field swallows Alt+Tab cycling while Alt is still held.
- Filtered-out windows stay reachable by Tab (stale entries or index).
- Query text leaks into the G/M/+/- shortcuts, or those fire while typing.
- Pinning is lost when the query becomes empty.
- The deck closes on Alt release while pinned with a query.

## Constraints

- The deck already holds an exclusive keyboard grab while open
  (`WlrKeyboardFocus.Exclusive`); the TextField shares that grab.
- Alt may still be physically held when the pin opens; printable input is
  only meaningful after release.
- `pruneEntries()` runs on Hyprland window-list changes and must keep the
  query in force.
- MRU order comes from `focusHistoryID`; filtering must not reorder it.
- QML only. Verification: `tests/qml-compile-check.sh` on the changed file and
  the QML test runner (`tests/run-qml-tests.sh`).

## Approach

Chosen: **A - filter the existing deck in place.**

- Add `searchQuery` and a TextField row between the header pill and the deck,
  visible while `locked`.
- Add `displayEntries`: empty query returns `entries`; otherwise a stable
  partition of matches (class substring matches, then title-only matches),
  both in MRU order.
- Card repeaters, grid column math, `selectedEntry` and `step()` read
  `displayEntries`; the selected index clamps to the first item when the list
  changes. `pruneEntries()` prunes the base list and re-clamps.
- The field forwards Up/Down/Left/Right to the existing step handlers, Enter to
  `commit()`, Esc to clear-or-cancel.
- The stage-level single-key shortcuts (G, M, +, -) are ignored while the field
  has focus.

Rejected:

- **B - separate results list**: duplicates the card list and leaves two
  highlight models to keep in sync.
- **C - extend LauncherSearch with a windows provider**: larger surface and
  pulls the launcher UI into the pinned deck.

## Left to the builder

- Exact styling of the field (reuse the pill tokens vs a dedicated bar).
- Whether the field also appears in the pinned Overview Windows mode.
- Test shape: extract the match ranking into a small JS function so a QML
  unit test can cover it without instantiating the whole deck.
