# Window Search in the Pinned Window Switcher Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the user type an app name into the pinned Alt+Tab deck and jump to a matching window.

**Architecture:** A pure JS module ranks and filters window entries (app-name matches first, then title-only matches, MRU order preserved). The deck renders the filtered list through one `displayEntries` property, and a TextField shown while pinned forwards arrows/Enter/Esc to the existing selection and commit handlers.

**Tech Stack:** Quickshell QML (Qt Quick 6), Qt Quick Test, qmllint.

**Spec:** `docs/superpowers/specs/2026-12-14-window-switcher-search-design.md`

## Global Constraints

- QML only; no new config options (spec Non-goals).
- The unpinned hold-Alt deck behaves exactly as today.
- Matching is case-insensitive; app name (window class) matches rank before title-only matches; Hyprland MRU order (`focusHistoryID`) is preserved inside each group.
- The deck already holds an exclusive keyboard grab while open (`WlrKeyboardFocus.Exclusive`).
- New user-facing strings go through `Translation.tr`.
- All commands run from the end4-pC repository root.

## Review Focus

1. Typing right after Ctrl+Alt+Tab while Alt is still physically held: Alt+letter chords may fire the compositor's G/M/+/- shortcuts instead of entering text. Expected once Alt is released: every printable key goes to the field and the deck shortcuts stop firing.
2. A query that matches nothing: the deck is empty. Enter must be a no-op instead of focusing a stale card, and the caption must say there is no match.
3. The highlighted window disappearing (closed, minimized) while a query is active: pruning must leave the highlight on a still-visible card or clamp it, never on a filtered-out window.
4. Edge queries: whitespace-only behaves like empty (full MRU deck), mixed case matches, an entry with no class or title does not throw.
5. Grid view with a narrowed list: `gridColumns`/`gridRows` must never divide by zero or turn into NaN when the filtered list is empty or has one item.

Each line is pinned by a test or a verification step in the task that owns the code.

---

### Task 1: Window match ranking in `WindowSearch.js`

**Files:**
- Create: `modules/common/functions/WindowSearch.js`
- Test: `modules/common/functions/tst_window_search.qml`

**Interfaces:**
- Consumes: window entries shaped `{ windowData: { class, title } }` - the shape `buildEntries()` already produces in `WindowSwitcher.qml`.
- Produces:
  - `normalizeQuery(text: string) -> string` - trimmed, lowercased.
  - `matches(entry, query: string) -> bool` - app name or title contains the normalized query; an empty query matches everything.
  - `filterEntries(entries: array, query: string) -> array` - empty query returns `entries` in order; otherwise a stable partition: app-name matches first, title-only matches after, input order preserved inside each group.

- [ ] **Step 1: Write the failing test**

Create `modules/common/functions/tst_window_search.qml`:

```qml
import QtQuick
import QtTest
import "WindowSearch.js" as WindowSearch

TestCase {
    name: "WindowSearch"

    function entry(app, title) {
        return { windowData: { class: app, title: title } };
    }

    function test_empty_query_keeps_every_entry_in_order() {
        const entries = [entry("Firefox", "Docs"), entry("Kitty", "Shell")];
        const result = WindowSearch.filterEntries(entries, "");
        compare(result.length, 2);
        compare(result[0].windowData.class, "Firefox");
        compare(result[1].windowData.class, "Kitty");
    }

    function test_whitespace_query_behaves_like_empty() {
        const entries = [entry("Firefox", "Docs")];
        compare(WindowSearch.filterEntries(entries, "   ").length, 1);
    }

    function test_app_name_match_is_case_insensitive() {
        const entries = [entry("Firefox", "Docs")];
        compare(WindowSearch.filterEntries(entries, "FIRE").length, 1);
    }

    function test_app_matches_rank_before_title_only_matches() {
        const titleOnly = entry("Kitty", "Firefox release notes");
        const appMatch = entry("Firefox", "Docs");
        const result = WindowSearch.filterEntries([titleOnly, appMatch], "firefox");
        compare(result.length, 2);
        compare(result[0].windowData.class, "Firefox");
        compare(result[1].windowData.class, "Kitty");
    }

    function test_mru_order_is_preserved_within_a_group() {
        const first = entry("Firefox", "A");
        const second = entry("Firefox", "B");
        const result = WindowSearch.filterEntries([first, second], "firefox");
        compare(result[0].windowData.title, "A");
        compare(result[1].windowData.title, "B");
    }

    function test_no_match_returns_empty() {
        compare(WindowSearch.filterEntries([entry("Firefox", "Docs")], "zzz").length, 0);
    }

    function test_missing_fields_do_not_throw() {
        compare(WindowSearch.filterEntries([{}], "x").length, 0);
        compare(WindowSearch.filterEntries([], "x").length, 0);
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions/tst_window_search.qml`

Expected: FAIL - the test file cannot resolve `WindowSearch` because `WindowSearch.js` does not exist yet.

- [ ] **Step 3: Implement `modules/common/functions/WindowSearch.js`**

```js
.pragma library

function normalizeQuery(text) {
    return String(text ?? "").trim().toLowerCase();
}

function matches(entry, query) {
    const queryText = normalizeQuery(query);
    if (queryText === "")
        return true;
    const app = String(entry?.windowData?.class ?? "").toLowerCase();
    const title = String(entry?.windowData?.title ?? "").toLowerCase();
    return app.includes(queryText) || title.includes(queryText);
}

function filterEntries(entries, query) {
    const list = entries ?? [];
    const queryText = normalizeQuery(query);
    if (queryText === "")
        return list;
    const appMatches = [];
    const titleMatches = [];
    for (const entry of list) {
        const app = String(entry?.windowData?.class ?? "").toLowerCase();
        const title = String(entry?.windowData?.title ?? "").toLowerCase();
        if (app.includes(queryText))
            appMatches.push(entry);
        else if (title.includes(queryText))
            titleMatches.push(entry);
    }
    return appMatches.concat(titleMatches);
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions/tst_window_search.qml`

Expected: PASS - `Totals: 7 passed, 0 failed`.

- [ ] **Step 5: Commit**

```bash
git add modules/common/functions/WindowSearch.js modules/common/functions/tst_window_search.qml
git commit -m "feat(window-switcher): add window search ranking"
```

---

### Task 2: Search field in the pinned deck

**Files:**
- Modify: `modules/ii/windowSwitcher/WindowSwitcher.qml`

**Interfaces:**
- Consumes: `WindowSearch.filterEntries(entries, query)` from Task 1.
- Produces: nothing other tasks rely on; `WindowSwitcher.qml` is the only consumer.

- [ ] **Step 1: Import the ranking module**

At the top of `modules/ii/windowSwitcher/WindowSwitcher.qml`, next to the other imports:

```qml
import "../../common/functions/WindowSearch.js" as WindowSearch
```

- [ ] **Step 2: Add the query state and the filtered list**

Next to `property bool locked: false`:

```qml
// Free-text filter over the deck. Editable only while pinned: the unpinned
// deck needs Alt for cycling, so letter keys stay shortcuts there.
property string searchQuery: ""
readonly property var displayEntries: WindowSearch.filterEntries(root.entries, root.searchQuery)

function setSearchQuery(text) {
    root.searchQuery = text;
    // The previous highlight may point past the narrowed list; the first
    // match is the useful landing spot. selectedEntry stays null when empty.
    root.selectedIndex = 0;
    if (!root.locked)
        safetyTimer.restart();
}
```

- [ ] **Step 3: Point every card-list reader at `displayEntries`**

Replace `root.entries` with `root.displayEntries` in exactly these places:

- `selectedEntry` (both the length guard and the index clamp)
- `baseGridColumns`, `gridColumns`, `gridRows` (the `root.entries.length || 1` factors)
- the `model:` of the deck `Repeater` and of the grid `Repeater`
- `step()` and `stepRows()` (`const count = ...`)
- `select(index)` (`index >= ... .length` bound check)

`root.entries` stays the MRU master list: `buildEntries()`, `pruneEntries()` and `commit()` keep using it. The `length || 1` guards keep an empty filtered list at one grid column and one row, never a division by zero.

- [ ] **Step 4: Keep the highlight valid after pruning**

In `pruneEntries()`, replace the `selectedIndex` block after `root.entries = next;`:

```qml
// The highlight lives in filtered space: look the window up in what is
// actually on screen and clamp when the query filtered it out.
const visible = root.displayEntries;
const visibleIndex = visible.findIndex(entry => entry.address === selectedAddress);
root.selectedIndex = visibleIndex >= 0
    ? visibleIndex
    : Math.min(root.selectedIndex, Math.max(0, visible.length - 1));
```

- [ ] **Step 5: Clear the query on close**

In `close()`:

```qml
root.searchQuery = "";
```

(Set the property directly, not through `setSearchQuery`, so closing does not restart the safety timer.)

- [ ] **Step 6: Add the search field row**

Between the header `Item` (the pill with workspace/counter chips) and `deckArea`:

```qml
Item {
    id: searchRow
    width: parent.width
    height: searchField.implicitHeight + 12
    // Covers both pin paths, Ctrl+Alt+Tab and Ctrl+Alt+` (Overview
    // Windows): in the latter the query narrows within the class filter.
    visible: root.locked

    ToolbarTextField {
        id: searchField
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 96, 520)
        placeholderText: Translation.tr("Search windows")
        onTextChanged: root.setSearchQuery(text)

        // The field owns the keyboard while pinned, so the deck's
        // navigation keys are forwarded explicitly.
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Up) {
                root.viewMode === "grid" ? root.stepRows(-1) : root.step(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                root.viewMode === "grid" ? root.stepRows(1) : root.step(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                root.step(-1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                root.step(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                // Cycling stays the compositor's job; accepting Tab here
                // keeps it from moving focus out of the field.
                event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.commit();
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape) {
                if (root.searchQuery !== "")
                    searchField.text = "";
                else
                    root.cancel();
                event.accepted = true;
            }
        }
    }
}
```

- [ ] **Step 7: Move focus with the pin**

Add to the root `Scope`:

```qml
onLockedChanged: {
    if (root.locked) {
        searchField.forceActiveFocus();
    } else {
        searchField.text = "";
        stage.forceActiveFocus();
    }
}
```

In `focusRetry.onTriggered`, focus the field when pinned:

```qml
onTriggered: root.locked ? searchField.forceActiveFocus() : stage.forceActiveFocus()
```

- [ ] **Step 8: Stop the single-key deck shortcuts while typing**

In `stage`'s `Keys.onPressed`, guard the four shortcut branches with `!searchField.activeFocus`:

```qml
} else if (!searchField.activeFocus && (event.nativeScanCode === 42 || event.key === Qt.Key_G)) {
...
} else if (!searchField.activeFocus && (event.nativeScanCode === 58 || event.key === Qt.Key_M)) {
...
} else if (!searchField.activeFocus && (event.key === Qt.Key_Plus || event.key === Qt.Key_Equal)) {
...
} else if (!searchField.activeFocus && event.key === Qt.Key_Minus) {
```

Escape, Enter and the arrow branches stay unguarded.

- [ ] **Step 9: Caption and hint for the search state**

In the caption pill, show the empty state:

```qml
text: root.selectedEntry?.windowData?.title
    ?? (root.searchQuery !== "" ? Translation.tr("No matching windows") : "")
```

and switch the fallback icon when nothing matches:

```qml
text: root.searchQuery !== "" && !root.selectedEntry ? "search_off" : "web_asset"
```

In the hint pill row, append (before the Esc hint):

```qml
Item { visible: root.locked; anchors.verticalCenter: parent.verticalCenter; width: 10; height: 1 }
KeyCap { visible: root.locked; label: "Type" }
StyledText {
    visible: root.locked
    anchors.verticalCenter: parent.verticalCenter
    text: Translation.tr("search")
    font.pixelSize: Appearance.font.pixelSize.smaller
    color: Appearance.colors.colOnSurfaceVariant
}
```

- [ ] **Step 10: Lint the changed QML**

Run: `./tests/qml-compile-check.sh modules/ii/windowSwitcher/WindowSwitcher.qml`

Expected: exit 0, no diagnostics for the file. A QML error here would take the whole shell down, so treat any new message as a failure.

- [ ] **Step 11: Re-run the ranking tests**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions`

Expected: all tests pass (including `WindowSearch`).

- [ ] **Step 12: Live check (needs a Hyprland session)**

Run the shell with `./scripts/quickshell-launch.sh`, then:

1. Alt+Tab (hold Alt, Tab, release): deck cycles exactly as before; no search field is visible.
2. Ctrl+Alt+Tab, release Alt, type part of an app name: only matching cards remain, the first match is highlighted.
3. Press Enter: the highlighted window is focused and the deck closes.
4. Reopen pinned, type, press Esc twice: first Esc clears the text (deck returns to full list), second Esc closes.
5. Alt+G in the pinned deck with the field empty: still toggles grid; with text in the field, typing `g` inserts a `g` instead of toggling.
6. Type a query that matches nothing: caption reads "No matching windows"; Enter does nothing.
7. Close one of the matching windows from elsewhere while the query is active: the deck keeps a valid highlight or drops the entry.

- [ ] **Step 13: Commit**

```bash
git add modules/ii/windowSwitcher/WindowSwitcher.qml
git commit -m "feat(window-switcher): search windows in the pinned deck"
```
