# Search Keyboard Fixes and Tab Improvements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix pinned window-switcher search focus, restore arrow-key caret movement in the launcher, add Emoji/Clipboard/Settings tabs with icon pills, make the Commands tab actionable, and show an explicit empty-results state.

**Architecture:** The Quickshell shell keeps all launcher logic in `services/LauncherSearch.qml` and the pure `modules/common/functions/LauncherTabs.js`; the ii overview widgets are thin views over those. The window switcher is a self-contained deck. Each task below changes one behaviour, pins it with a hosted QML test, a pure QML test, or a static Python wiring test (the repo's established pattern), and commits.

**Tech Stack:** QML (Quickshell), JavaScript helpers, Python `unittest` static wiring tests, Qt6 `qmltestrunner`, hosted shell test harness (`tests/shell-tests`).

**Spec:** `docs/superpowers/specs/2026-12-23-search-keyboard-and-tabs-design.md`

## Global Constraints

- Repository root: `/mnt/Other/THEMES/end4-pC`, branch `personal`. Work in place; stage only the files named by the task.
- No new translation keys. Every string used already exists in `translations/en_US.json`: "Settings", "Run", "Command", "Emojis", "Clipboard", "No results found", "search", "All", "Apps", "Links", "Commands", "Folders", "Media".
- The Waffle start menu reads `LauncherSearch.results` only; do not change its behaviour or `computeAllResults()` without an options argument.
- `services/LauncherSearch.qml` and `modules/ii/overview/SearchBar.qml` are in `tests/coverage-exemptions.txt`. Do not add new exempt files.
- Gates (from the repo root):
  - Python: `./tests/run-python-tests.sh` (one file: `python3 -m unittest tests.test_<name> -v`)
  - Pure QML JS tests: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions`
  - Hosted QML tests: `QUICKSHELL_TEST_FILES=tst_<name>.qml ./tests/run-shell-tests.sh` (needs the live Wayland session)
  - Compile/lint one file: `./tests/qml-compile-check.sh --quick <path/to/File.qml>`
  - Full suite at the end: `./tests/run-all.sh`
- QML style: 4-space indent, `.qmlformat.ini` conventions. Comments explain *why*, not what.
- Commit after every task with the message given in the task.

## Review Focus

- **Caret vs tab in the launcher field:** plain Left/Right must move the text cursor; only Alt+Left/Right may switch category tabs (Task 2).
- **Pinned switcher:** after pinning, G / M / + / - must still act, Ctrl+K must enter and leave the field, and Tab must not steal focus into the field (Task 1).
- **Empty state:** it must not flash while the 200 ms query debounce is pending, and must disappear the instant results exist (Task 8).
- **Tab strip with 9 categories:** a label must never truncate to "Com..."; when the row is tight, labels drop entirely in favour of icons (Task 6).
- **Emoji/Clipboard tabs:** typing `:` / `;` must land in the matching tab even from another tab, and the tab must still produce results when the prefix is absent (default tab, persisted query) (Task 4).

---

### Task 1: Pinned window switcher keeps deck focus; Ctrl+K owns search

**Files:**
- Modify: `modules/ii/windowSwitcher/WindowSwitcher.qml` (`onLockedChanged` ~110-117, `focusRetry` ~761-765, stage `Keys.onPressed` ~684-732, search field `Keys.onPressed` ~962-989, footer hint ~1261-1269)
- Test: `tests/test_window_switcher_search_focus.py` (create)

**Interfaces:**
- Consumes: existing properties `root.locked`, `root.searchQuery`, `searchField`, `stage`.
- Produces: focus policy only - no new API. Later tasks do not depend on this.

- [ ] **Step 1: Write the failing static test**

```python
#!/usr/bin/env python3
"""The pinned deck keeps its shortcuts; Ctrl+K is the only way into search."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SOURCE = (REPO / "modules/ii/windowSwitcher/WindowSwitcher.qml").read_text(encoding="utf-8")


def lines_after(marker, count):
    index = SOURCE.index(marker)
    return "\n".join(SOURCE[index:].splitlines()[:count])


class WindowSwitcherSearchFocusTests(unittest.TestCase):
    def test_pinning_does_not_focus_the_field(self):
        # onLockedChanged has no nested braces, so the body is plain text.
        match = re.search(r"onLockedChanged:\s*\{(?P<body>[^}]*)\}", SOURCE)
        self.assertIsNotNone(match)
        self.assertIn("stage.forceActiveFocus()", match.group("body"))
        self.assertNotIn("searchField.forceActiveFocus()", match.group("body"))

    def test_focus_retry_returns_to_the_deck(self):
        window = lines_after("id: focusRetry", 10)
        self.assertIn("stage.forceActiveFocus()", window)
        self.assertNotIn("searchField.forceActiveFocus()", window)

    def test_ctrl_k_enters_search(self):
        window = lines_after("root.locked && event.key === Qt.Key_K", 3)
        self.assertIn("searchField.forceActiveFocus()", window)

    def test_ctrl_k_leaves_search(self):
        window = lines_after("id: searchField", 45)
        self.assertIn("event.key === Qt.Key_K", window)
        self.assertIn("stage.forceActiveFocus()", window)

    def test_stage_swallows_tab(self):
        # The stage handler is the first Keys.onPressed in the file.
        window = lines_after("Keys.onPressed: event => {", 80)
        self.assertIn("Qt.Key_Tab", window)

    def test_footer_hint_names_ctrl_k(self):
        self.assertIn('label: "Ctrl K"', SOURCE)


if __name__ == "__main__":
    unittest.main()
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `python3 -m unittest tests.test_window_switcher_search_focus -v`
Expected: FAIL - `onLockedChanged` currently calls `searchField.forceActiveFocus()` and no `Ctrl K` cap exists.

- [ ] **Step 3: Change `onLockedChanged`**

```qml
    onLockedChanged: {
        if (!root.locked)
            searchField.text = "";
        // The deck keeps the keyboard after pinning, so G/M/+/- stay live.
        // Ctrl+K is the explicit way into the search field.
        stage.forceActiveFocus();
    }
```

- [ ] **Step 4: Change `focusRetry` and the stage key handler**

`focusRetry.onTriggered`:
```qml
                onTriggered: {
                    // An explicit Ctrl+K may already have moved focus.
                    if (!searchField.activeFocus)
                        stage.forceActiveFocus();
                }
```

Stage `Keys.onPressed`, as the first branches:
```qml
                if (event.key === Qt.Key_Escape) {
                    // The 2026-12-14 contract: Esc clears a query first, a
                    // second Esc closes. The query can exist while the deck,
                    // not the field, has focus.
                    if (root.searchQuery !== "")
                        searchField.text = "";
                    else
                        root.cancel();
                    event.accepted = true;
                } else if (root.locked && event.key === Qt.Key_K
                           && (event.modifiers & Qt.ControlModifier)) {
                    searchField.forceActiveFocus();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                    // Focus is not a second search entry: Ctrl+K is.
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.commit();
                    event.accepted = true;
                } // ... existing Left/Right/Up/Down/G/M/+/- branches unchanged
```

- [ ] **Step 5: Add Ctrl+K to the search field**

In `searchField.Keys.onPressed`, before the Tab branch:
```qml
                            } else if (event.key === Qt.Key_K
                                       && (event.modifiers & Qt.ControlModifier)) {
                                stage.forceActiveFocus();
                                event.accepted = true;
```

- [ ] **Step 6: Update the footer hint**

Replace `KeyCap { visible: root.locked; label: "Type" }` with `KeyCap { visible: root.locked; label: "Ctrl K" }` (the following "search" text stays).

- [ ] **Step 7: Run the test and the compile check**

Run: `python3 -m unittest tests.test_window_switcher_search_focus -v`
Expected: PASS (5 tests)
Run: `./tests/qml-compile-check.sh --quick modules/ii/windowSwitcher/WindowSwitcher.qml`
Expected: exit 0

- [ ] **Step 8: Commit**

```bash
git add modules/ii/windowSwitcher/WindowSwitcher.qml tests/test_window_switcher_search_focus.py
git commit -m "fix(window-switcher): keep deck shortcuts live when pinned"
```

---

### Task 2: Launcher field arrows move the caret; Alt+arrows switch tabs

**Files:**
- Modify: `modules/ii/overview/SearchBar.qml` (`Keys.onPressed` ~114-128 and its comment)
- Test: `tests/test_search_zone_navigation_wiring.py` (`test_field_forwards_arrows_while_it_has_focus` ~70-76)

**Interfaces:**
- Consumes: `signal arrowKey(int key)` (already exists), `SearchWidget.handleArrowKey(key)` (unchanged).
- Produces: no new API. Wrapper-level arrow-to-tabs handling in `SearchWidget.qml` stays as-is.

- [ ] **Step 1: Update the test to the new contract (fails first)**

Replace `test_field_forwards_arrows_while_it_has_focus` with:

```python
    def test_field_forwards_arrows_while_it_has_focus(self):
        # The TextField consumes arrow keys itself. Up/Down always navigate
        # results; Left/Right only with Alt, so plain arrows keep moving the
        # caret.
        self.assertIn("signal arrowKey(int key)", BAR)
        self.assertIn("onArrowKey", WIDGET)
        self.assertIsNotNone(re.search(
            r"event\.key === Qt\.Key_Up \|\| event\.key === Qt\.Key_Down", BAR))
        self.assertIsNotNone(re.search(
            r"\(event\.key === Qt\.Key_Left \|\| event\.key === Qt\.Key_Right\)\s*"
            r"&& \(event\.modifiers & Qt\.AltModifier\)", BAR))
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `python3 -m unittest tests.test_search_zone_navigation_wiring -v`
Expected: FAIL - the Alt+Modifier condition does not exist yet.

- [ ] **Step 3: Edit `SearchBar.qml`**

```qml
        // The TextField consumes Tab and arrows before they can bubble to the
        // widget's handler, so forward them explicitly: Tab applies the
        // highlighted option, Up/Down move results, Alt+Left/Right change tabs.
        // Plain Left/Right stay with the TextField to place the caret.
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                // Qt delivers Shift+Tab as Key_Backtab, not Key_Tab + modifier.
                root.tabKey(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier),
                            event.modifiers & Qt.ControlModifier);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                root.arrowKey(event.key);
                event.accepted = true;
            } else if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right)
                       && (event.modifiers & Qt.AltModifier)) {
                root.arrowKey(event.key);
                event.accepted = true;
            }
        }
```

- [ ] **Step 4: Run the test**

Run: `python3 -m unittest tests.test_search_zone_navigation_wiring -v`
Expected: PASS (all tests)
Run: `./tests/qml-compile-check.sh --quick modules/ii/overview/SearchBar.qml`
Expected: exit 0

- [ ] **Step 5: Commit**

```bash
git add modules/ii/overview/SearchBar.qml tests/test_search_zone_navigation_wiring.py
git commit -m "fix(launcher): let arrows move the text cursor, Alt+arrows switch tabs"
```

---

### Task 3: LauncherTabs gains emojis, clipboard and settings categories

**Files:**
- Modify: `modules/common/functions/LauncherTabs.js` (`categoryOrder` line 3, `prefixCategories` lines 5-16)
- Test: `modules/common/functions/tst_launcher_tabs.qml`

**Interfaces:**
- Produces: `LauncherTabs.categoryOrder` includes `"settings"`, `"emojis"`, `"clipboard"`; `LauncherTabs.isValidCategory("settings"|"emojis"|"clipboard") === true`; `LauncherTabs.parsePrefix("settings:x").category === "settings"`.

- [ ] **Step 1: Extend the QML test (fails first)**

In `tst_launcher_tabs.qml`:
- `allCategories` becomes `["apps", "links", "commands", "emojis", "clipboard", "folders", "media", "settings"]`.
- The fixture loop becomes `for (const id of [...allCategories, "math"])`.
- `test_prefix_aliases` changes its settings line to `compare(LauncherTabs.parsePrefix("settings:theme").category, "settings");`
- Add:

```qml
    function test_new_categories_are_valid() {
        for (const id of ["emojis", "clipboard", "settings"])
            verify(LauncherTabs.isValidCategory(id), id + " must be a tab category");
    }

    function test_new_categories_have_dedicated_tabs() {
        const capsWithNew = Object.assign({}, caps, { settings: 2, emojis: 2, clipboard: 2 });
        for (const id of ["emojis", "clipboard", "settings"]) {
            const results = LauncherTabs.selectTabResults(fixture, id, capsWithNew, allCategories, 15);
            verify(results.length > 0, id + " tab must return its own results");
            verify(results.every(entry => entry.category === id));
        }
    }
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions`
Expected: FAIL in `tst_launcher_tabs.qml` - `isValidCategory("emojis")` is false, `settings:` parses as `commands`.

- [ ] **Step 3: Edit `LauncherTabs.js`**

```javascript
var categoryOrder = ["apps", "commands", "settings", "emojis", "clipboard", "folders", "media", "math", "links"];
```
and in `prefixCategories` change `settings: "commands"` to `settings: "settings"`.

- [ ] **Step 4: Re-run the pure QML tests**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions`
Expected: PASS (all `tst_*.qml` in the directory)

- [ ] **Step 5: Commit**

```bash
git add modules/common/functions/LauncherTabs.js modules/common/functions/tst_launcher_tabs.qml
git commit -m "feat(launcher-tabs): add emoji, clipboard and settings categories"
```

---

### Task 4: Emoji/Clipboard tabs activate their prefix and work without it

**Files:**
- Modify: `services/LauncherSearch.qml` (`categoryCaps` 46-51, `onQueryChanged` 163-193, clipboard branch 768-770, emoji branch 851-853, tags at 850/867, new `activateCategory` next to `setActiveCategory` 55-63)
- Modify: `modules/common/Config.qml` (`enabledCategories` line 1404)
- Test: `tests/shell-tests/tst_launcher_search.qml`
- Test: `tests/shell-tests/tst_search_keyboard.qml`
- Test: `tests/test_launcher_tabs_config.py` (`test_config_exposes_tab_options` line 20)

**Interfaces:**
- Consumes: `LauncherTabs.isCategoryEnabled`, `LauncherTabs.isValidCategory` (Task 3), `LauncherSearch.prefixConsumed(string text)` (existing signal, SearchBar writes it into the field).
- Produces:
  - `LauncherSearch.activateCategory(category: string) -> bool` - sets the category and, for `emojis`/`clipboard`, ensures its prefix in the query and emits `prefixConsumed`.
  - `LauncherSearch.emojiTabActive` / `LauncherSearch.clipboardTabActive` (readonly bools).
  - Emoji results carry `category: "emojis"`, clipboard results `category: "clipboard"`.

- [ ] **Step 1: Update the tests (fails first)**

`tests/test_launcher_tabs_config.py` line 20:
```python
            'property list<string> enabledCategories: ["apps", "links", "commands", "emojis", "clipboard", "folders", "media", "settings"]',
```

In `tst_launcher_search.qml`:
- `test_tab_results_carry_stable_category_ids`: allowed list becomes `["apps", "links", "commands", "settings", "folders", "media", "math"]`.
- `test_all_tab_includes_settings_hits`: wrap it so it works on any user config:
```qml
    function test_all_tab_includes_settings_hits() {
        resetTabs();
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        if (!enabled.includes("settings"))
            Config.options.search.tabs.enabledCategories = enabled.concat(["settings"]);
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.query = "transparency";
        tryCompare(LauncherSearch, "resultQuery", "transparency", 1000);
        wait(150);
        const hits = LauncherSearch.tabResults.filter(
            entry => String(entry.type).startsWith(Translation.tr("Settings")));
        verify(hits.length > 0,
            "All tab must include settings hits: " + JSON.stringify(LauncherSearch.tabResults.map(e => e.type)));
        verify(hits.some(entry => entry.control !== null),
            "settings hits must keep at least one inline control");
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }
```
- Add:
```qml
    function test_clipboard_tab_works_without_prefix() {
        resetTabs();
        const saved = Cliphist.entries;
        // The hosted suite reads the user's layered config: force the
        // category on, then restore it.
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        if (!enabled.includes("clipboard"))
            Config.options.search.tabs.enabledCategories = enabled.concat(["clipboard"]);
        Cliphist.entries = ["12\ttab clipboard note"];
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "clipboard";
        LauncherSearch.query = "tab clipboard";
        tryCompare(LauncherSearch, "resultQuery", "tab clipboard", 1000);
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.clipboard && entry.name === "tab clipboard note"), 2000,
            "clipboard tab must show entries without the ; prefix");
        Cliphist.entries = saved;
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }

    function test_typing_char_prefix_switches_tab() {
        resetTabs();
        const enabled = Array.from(Config.options.search.tabs.enabledCategories);
        const wanted = enabled.concat(["clipboard", "emojis"].filter(id => !enabled.includes(id)));
        Config.options.search.tabs.enabledCategories = wanted;
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "apps";
        LauncherSearch.query = ";anything";
        compare(LauncherSearch.activeCategory, "clipboard");
        LauncherSearch.query = ":face";
        compare(LauncherSearch.activeCategory, "emojis");
        // The text is not consumed, unlike the word prefixes.
        compare(LauncherSearch.query, ":face");
        Config.options.search.tabs.enabledCategories = enabled;
        resetTabs();
    }

    function test_activate_category_ensures_prefix() {
        resetTabs();
        LauncherSearch.activateCategory("emojis");
        verify(LauncherSearch.query.startsWith(Config.options.search.prefix.emojis));
        LauncherSearch.activateCategory("clipboard");
        verify(LauncherSearch.query.startsWith(Config.options.search.prefix.clipboard));
        verify(!LauncherSearch.query.startsWith(Config.options.search.prefix.emojis));
        resetTabs();
    }
```

In `tst_search_keyboard.qml` (needs the widget for the TextField):
```qml
    function test_activate_category_updates_field_text() {
        reset();
        const widget = createWidget();
        LauncherSearch.activateCategory("emojis");
        tryCompare(widget.searchBar.searchInput, "text", Config.options.search.prefix.emojis);
        widget.destroy();
        reset();
    }
```

- [ ] **Step 2: Run them and confirm they fail**

Run: `python3 -m unittest tests.test_launcher_tabs_config -v`
Expected: FAIL on the enabledCategories string.
Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml ./tests/run-shell-tests.sh`
Run: `QUICKSHELL_TEST_FILES=tst_search_keyboard.qml ./tests/run-shell-tests.sh`
Expected: FAIL on the new/changed cases (no `activateCategory`, clipboard tab empty, field text not updated).

- [ ] **Step 3: Implement in `LauncherSearch.qml`**

Caps:
```qml
    property var categoryCaps: ({
        apps: 8, commands: 4, settings: 3, emojis: 2, clipboard: 2,
        folders: 3, media: 3, math: 1,
        links: Config.options.search.tabs.linksInAll ? 2 : 0
    })
```

Next to `setActiveCategory`:
```qml
    readonly property bool emojiTabActive: root.tabbedSearchActive && root.activeCategory === "emojis"
    readonly property bool clipboardTabActive: root.tabbedSearchActive && root.activeCategory === "clipboard"

    // A prefix tab writes its prefix into the field, so the strip and the
    // search bar agree about what is searched. prefixConsumed is what pushes
    // the text into the TextField (the Synchronizer only reads the other
    // way). Keyboard tab cycling (moveSelection) never rewrites text.
    function activateCategory(category) {
        const id = String(category ?? "all");
        if (id === "emojis" || id === "clipboard") {
            root.ensurePrefix(id === "emojis"
                ? Config.options.search.prefix.emojis
                : Config.options.search.prefix.clipboard);
            root.prefixConsumed(root.query);
        }
        return root.setActiveCategory(id);
    }
```

`onQueryChanged`, after the word-prefix `return` block:
```qml
        // The character prefixes (; : ) select their tab the same way word
        // prefixes do, but without consuming the text: the engine still needs
        // the prefix to pick the source.
        if (root.tabbedSearchActive && !root.internalPrefixUpdate) {
            const charTab = root.hasPrefix(root.query, Config.options.search.prefix.emojis) ? "emojis"
                : root.hasPrefix(root.query, Config.options.search.prefix.clipboard) ? "clipboard" : "";
            if (charTab !== "" && root.activeCategory !== charTab
                    && LauncherTabs.isCategoryEnabled(Config.options.search.tabs.enabledCategories, charTab))
                root.activeCategory = charTab;
        }
```

Clipboard branch (768-770) - the tab stands in for the prefix so a persisted query or the default category still works:
```qml
        if (root.hasPrefix(root.resultQuery, Config.options.search.prefix.clipboard) || root.clipboardTabActive) {
            // Clipboard
            const searchString = root.hasPrefix(root.resultQuery, Config.options.search.prefix.clipboard)
                ? StringUtils.cleanPrefix(root.resultQuery, Config.options.search.prefix.clipboard)
                : root.resultQuery;
```
Emoji branch (851-853) mirrors it with `emojiTabActive` and `prefix.emojis`.

Tag changes: line 850 `tagCategory(..., "clipboard", true)`, line 867 `tagCategory(..., "emojis", true)`.

`Config.qml`:
```qml
                    property list<string> enabledCategories: ["apps", "links", "commands", "emojis", "clipboard", "folders", "media", "settings"]
```

- [ ] **Step 4: Re-run the tests**

Run: `python3 -m unittest tests.test_launcher_tabs_config -v`
Expected: PASS
Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml ./tests/run-shell-tests.sh`
Run: `QUICKSHELL_TEST_FILES=tst_search_keyboard.qml ./tests/run-shell-tests.sh`
Expected: PASS
Run: `./tests/qml-compile-check.sh --quick services/LauncherSearch.qml` and `--quick modules/common/Config.qml`
Expected: exit 0

- [ ] **Step 5: Commit**

```bash
git add services/LauncherSearch.qml modules/common/Config.qml tests/shell-tests/tst_launcher_search.qml tests/shell-tests/tst_search_keyboard.qml tests/test_launcher_tabs_config.py
git commit -m "feat(launcher): activate emoji/clipboard tabs and their prefixes"
```

---

### Task 5: Commands tab always offers Run; Settings get their own category

**Files:**
- Modify: `services/LauncherSearch.qml` (settings tag line 1150, Run-row condition 1353-1363)
- Test: `tests/shell-tests/tst_launcher_search.qml`

**Interfaces:**
- Consumes: `settings` category from Task 3/4.
- Produces: with `activeCategory === "commands"` and a non-empty query, `LauncherSearch.tabResults` contains an entry with `type === Translation.tr("Command")` and `name` equal to the query without the `$` prefix.

- [ ] **Step 1: Add the failing tests**

```qml
    function test_commands_tab_offers_run_row() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "echo hello";
        tryCompare(LauncherSearch, "resultQuery", "echo hello", 1000);
        tryVerify(() => LauncherSearch.tabResults.some(
            entry => entry.type === Translation.tr("Command") && entry.name === "echo hello"), 2000,
            "commands tab must offer to run the typed text");
        resetTabs();
    }

    function test_commands_tab_does_not_list_settings() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "transparency";
        tryCompare(LauncherSearch, "resultQuery", "transparency", 1000);
        wait(150);
        for (const entry of LauncherSearch.tabResults)
            verify(!String(entry.type).startsWith(Translation.tr("Settings")),
                "settings belong to their own tab now: " + entry.type);
        resetTabs();
    }

    function test_run_row_is_not_offered_for_empty_query() {
        resetTabs();
        LauncherSearch.tabbedSearchActive = true;
        LauncherSearch.activeCategory = "commands";
        LauncherSearch.query = "";
        tryCompare(LauncherSearch, "resultQuery", "", 1000);
        wait(150);
        for (const entry of LauncherSearch.tabResults)
            verify(entry.type !== Translation.tr("Command"), "empty Run row must not appear");
        resetTabs();
    }
```

- [ ] **Step 2: Run and confirm they fail**

Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml ./tests/run-shell-tests.sh`
Expected: FAIL - the Commands tab has no Run row for plain text, and Settings still appear there.

- [ ] **Step 3: Implement**

Line 1150: `tagCategory(settingsFactories, "settings");`

Run-row condition:
```qml
        const commandsTabWantsRun = root.tabbedSearchActive
            && root.activeCategory === "commands" && root.resultQuery.trim() !== "";
        if (startsWithNumber || startsWithMathPrefix) {
            result.push(mathFactory);
        } else if (startsWithShellCommandPrefix || root.completionActive || commandsTabWantsRun) {
            result.push(commandFactory);
        } else if (startsWithWebSearchPrefix) {
```

- [ ] **Step 4: Re-run**

Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml ./tests/run-shell-tests.sh`
Expected: PASS
Run: `./tests/qml-compile-check.sh --quick services/LauncherSearch.qml`
Expected: exit 0

- [ ] **Step 5: Commit**

```bash
git add services/LauncherSearch.qml tests/shell-tests/tst_launcher_search.qml
git commit -m "feat(launcher): split settings out of commands and always offer run"
```

---

### Task 6: Tab strip shows icons with adaptive labels

**Files:**
- Modify: `modules/ii/overview/CategoryTabs.qml` (whole delegate, `moveSelection` 31-38, `labelFor` 40-50)
- Test: `tests/shell-tests/tst_CategoryTabs.qml`
- Test: `tests/test_search_tab_fit_wiring.py`
- Test: `tests/test_launcher_tabs_wiring.py` (line 20)

**Interfaces:**
- Consumes: `LauncherSearch.activateCategory` (Task 4).
- Produces: `CategoryTabs.iconFor(id: string) -> string`, `CategoryTabs.labelsFit: bool`.

- [ ] **Step 1: Update the tests (fails first)**

`tst_CategoryTabs.qml`:
```qml
        compare(tabs.labelFor("emojis"), Translation.tr("Emojis"));
        compare(tabs.labelFor("clipboard"), Translation.tr("Clipboard"));
        compare(tabs.labelFor("settings"), Translation.tr("Settings"));
        compare(tabs.iconFor("apps"), "apps");
        compare(tabs.iconFor("emojis"), "add_reaction");
        compare(tabs.iconFor("clipboard"), "content_paste_search");
        compare(tabs.iconFor("settings"), "settings");
```
and replace `compare(repeater.count, 6)` with `compare(repeater.count, tabs.tabIds().length)`.

`test_launcher_tabs_wiring.py` line 20 keeps the keyboard-cycling assertion and adds the click one:
```python
        self.assertIn("LauncherSearch.setActiveCategory(", strip)  # moveSelection
        self.assertIn("LauncherSearch.activateCategory(", strip)   # click writes the prefix
```

`test_search_tab_fit_wiring.py` becomes:
```python
class TabFitTests(unittest.TestCase):
    def test_tabs_carry_icons(self):
        self.assertIn("MaterialSymbol", SOURCE)
        self.assertIn("function iconFor(", SOURCE)
        for icon in ("add_reaction", "content_paste_search", "terminal", "travel_explore"):
            self.assertIn(icon, SOURCE)

    def test_labels_are_all_or_nothing(self):
        self.assertIn("readonly property bool labelsFit", SOURCE)
        self.assertIn("visible: root.labelsFit", SOURCE)
        self.assertNotIn("elide: Text.ElideRight", SOURCE)

    def test_selected_pill_is_subtle(self):
        self.assertIn("Appearance.colors.colTertiaryContainer", SOURCE)
        self.assertIn("Appearance.colors.colOnTertiaryContainer", SOURCE)
        self.assertNotIn("tab.selected ? Appearance.colors.colPrimary", SOURCE)
```

- [ ] **Step 2: Run and confirm they fail**

Run: `QUICKSHELL_TEST_FILES=tst_CategoryTabs.qml ./tests/run-shell-tests.sh`
Run: `python3 -m unittest tests.test_search_tab_fit_wiring tests.test_launcher_tabs_wiring -v`
Expected: FAIL

- [ ] **Step 3: Implement in `CategoryTabs.qml`**

Add `import qs.modules.common.widgets`. Replace the root's hard-coded `implicitWidth` with the adaptive measurement:
```qml
    TextMetrics {
        id: labelMetrics
        font.pixelSize: Appearance.font.pixelSize.small
    }

    function labeledWidth(id) {
        labelMetrics.text = root.labelFor(id);
        return 18 + 4 + labelMetrics.advanceWidth + 24; // icon + gap + text + padding
    }

    readonly property real labeledTotalWidth: {
        const ids = root.tabIds();
        let total = 0;
        for (const id of ids)
            total += root.labeledWidth(id);
        return total + Math.max(0, ids.length - 1) * root.spacing;
    }

    // All labels or none: a truncated "Com..." is worse than a bare icon.
    readonly property bool labelsFit: root.width >= root.labeledTotalWidth
```
Keep `Layout.topMargin/bottomMargin/fillWidth/spacing`; drop the manual `implicitWidth`.

`iconFor`:
```qml
    function iconFor(id) {
        switch (id) {
        case "apps": return "apps"
        case "links": return "travel_explore"
        case "commands": return "terminal"
        case "emojis": return "add_reaction"
        case "clipboard": return "content_paste_search"
        case "folders": return "folder_open"
        case "media": return "play_circle"
        case "settings": return "settings"
        default: return "search"
        }
    }
```
`labelFor` gains the three cases.

Delegate: keep the `Rectangle`, but replace the lone `Text` with a centred Row:
```qml
            Layout.preferredWidth: root.labelsFit ? root.labeledWidth(tab.modelData) : 36

            Row {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 18
                    text: root.iconFor(tab.modelData)
                    color: tab.selected ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                }
                Text {
                    id: label
                    visible: root.labelsFit
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.labelFor(tab.modelData)
                    color: tab.selected ? Appearance.colors.colOnTertiaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }
```
MouseArea and colors stay. The click handler calls
`LauncherSearch.activateCategory(tab.modelData)`; `moveSelection` keeps
`LauncherSearch.setActiveCategory(...)` so cycling tabs never rewrites the
query text.

- [ ] **Step 4: Re-run**

Run: `QUICKSHELL_TEST_FILES=tst_CategoryTabs.qml ./tests/run-shell-tests.sh`
Run: `python3 -m unittest tests.test_search_tab_fit_wiring tests.test_launcher_tabs_wiring -v`
Run: `./tests/qml-compile-check.sh --quick modules/ii/overview/CategoryTabs.qml`
Expected: all pass / exit 0

- [ ] **Step 5: Commit**

```bash
git add modules/ii/overview/CategoryTabs.qml tests/shell-tests/tst_CategoryTabs.qml tests/test_search_tab_fit_wiring.py tests/test_launcher_tabs_wiring.py
git commit -m "feat(launcher-tabs): icon pills with adaptive labels"
```

---

### Task 7: Settings toggles for the new tabs

**Files:**
- Modify: `modules/ii/settings/pages/SpotlightConfig.qml` (Search content section, after the Commands switch ~78)
- Test: `tests/test_launcher_tabs_config.py`

**Interfaces:**
- Consumes: `page.setCategoryEnabled(category, enabled)` (already exists).
- Produces: no new API.

- [ ] **Step 1: Extend the test (fails first)**

In `test_launcher_tabs_config.py` add:
```python
    def test_settings_toggles_new_categories(self):
        text = source("modules/ii/settings/pages/SpotlightConfig.qml")
        for category in ("emojis", "clipboard", "settings"):
            self.assertIn(f'setCategoryEnabled("{category}", checked)', text)
```

- [ ] **Step 2: Run and confirm it fails**

Run: `python3 -m unittest tests.test_launcher_tabs_config -v`
Expected: FAIL

- [ ] **Step 3: Add the switches**

```qml
                ConfigSwitch {
                    buttonIcon: "add_reaction"
                    text: Translation.tr("Emojis")
                    checked: Config.options.search.tabs.enabledCategories.includes("emojis")
                    onCheckedChanged: page.setCategoryEnabled("emojis", checked)
                }
                ConfigSwitch {
                    buttonIcon: "content_paste_search"
                    text: Translation.tr("Clipboard")
                    checked: Config.options.search.tabs.enabledCategories.includes("clipboard")
                    onCheckedChanged: page.setCategoryEnabled("clipboard", checked)
                }
                ConfigSwitch {
                    buttonIcon: "settings"
                    text: Translation.tr("Settings")
                    checked: Config.options.search.tabs.enabledCategories.includes("settings")
                    onCheckedChanged: page.setCategoryEnabled("settings", checked)
                }
```

- [ ] **Step 4: Re-run**

Run: `python3 -m unittest tests.test_launcher_tabs_config -v`
Expected: PASS
Run: `./tests/qml-compile-check.sh --quick modules/ii/settings/pages/SpotlightConfig.qml`
Expected: exit 0

- [ ] **Step 5: Commit**

```bash
git add modules/ii/settings/pages/SpotlightConfig.qml tests/test_launcher_tabs_config.py
git commit -m "feat(settings): toggle emoji, clipboard and settings search tabs"
```

---

### Task 8: Empty-results state in the launcher

**Files:**
- Modify: `modules/ii/overview/SearchWidget.qml` (aliases ~28-31, `resultsWrapper` ~365-443)
- Test: `tests/shell-tests/tst_search_keyboard.qml`

**Interfaces:**
- Consumes: `LauncherSearch.resultQuery` (existing), `debounceTimer` (existing, inside the results ListView).
- Produces: `SearchWidget.emptyState` (alias to the empty row Item).

- [ ] **Step 1: Add the failing test**

In `tst_search_keyboard.qml`:
```qml
    function test_empty_results_show_empty_state() {
        reset();
        const widget = createWidget();
        LauncherSearch.query = "zzzzzznotfound";
        // No flash while the query debounce is still pending.
        compare(widget.emptyState.visible, false);
        tryCompare(LauncherSearch, "resultQuery", "zzzzzznotfound", 1000);
        tryVerify(() => widget.emptyState.visible, 3000, "empty state never appeared");
        compare(widget.resultsView.count, 0);
        widget.destroy();
        reset();
    }

    function test_results_hide_empty_state() {
        reset();
        const widget = createWidget();
        LauncherSearch.query = "idea";
        tryCompare(LauncherSearch, "resultQuery", "idea", 1000);
        tryVerify(() => widget.resultsView.count > 0, 3000);
        compare(widget.emptyState.visible, false);
        widget.destroy();
        reset();
    }
```

- [ ] **Step 2: Run and confirm it fails**

Run: `QUICKSHELL_TEST_FILES=tst_search_keyboard.qml ./tests/run-shell-tests.sh`
Expected: FAIL - `emptyState` does not exist.

- [ ] **Step 3: Implement in `SearchWidget.qml`**

Add an alias next to the others: `property alias emptyState: emptyResults`.

Add a settled property on the root:
```qml
    // The engine debounces the query and the list debounces the model, so the
    // empty row waits for both: otherwise it flashes on every keystroke.
    readonly property bool resultsSettled: LauncherSearch.resultQuery === LauncherSearch.query
        && !debounceTimer.running
```

Inside `resultsWrapper`, before the ListView:
```qml
                Item {
                    id: emptyResults
                    anchors.fill: parent
                    visible: root.showResults && appResults.count === 0 && root.resultsSettled
                    implicitHeight: emptyColumn.implicitHeight + 32

                    Column {
                        id: emptyColumn
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            anchors.horizontalCenter: parent.horizontalCenter
                            iconSize: 28
                            text: "search_off"
                            color: Appearance.colors.colOnSurfaceVariant
                        }
                        StyledText {
                            text: Translation.tr("No results found")
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }
```
Set the ListView `visible: appResults.count > 0` and the wrapper height:
```qml
                implicitHeight: emptyResults.visible
                    ? emptyResults.implicitHeight + appResults.topMargin + appResults.bottomMargin
                    : Math.min(600, appResults.contentHeight + appResults.topMargin + appResults.bottomMargin)
```
`MaterialSymbol`/`StyledText` already come from `qs.modules.common.widgets`, which the file imports.

- [ ] **Step 4: Re-run**

Run: `QUICKSHELL_TEST_FILES=tst_search_keyboard.qml ./tests/run-shell-tests.sh`
Expected: PASS
Run: `./tests/qml-compile-check.sh --quick modules/ii/overview/SearchWidget.qml`
Expected: exit 0

- [ ] **Step 5: Commit**

```bash
git add modules/ii/overview/SearchWidget.qml tests/shell-tests/tst_search_keyboard.qml
git commit -m "feat(launcher): show an empty-results state"
```

---

### Task 9: Final verification and design doc

**Files:**
- Add: `docs/superpowers/specs/2026-12-23-search-keyboard-and-tabs-design.md` (already written and approved)

- [ ] **Step 1: Run the full suite**

Run: `./tests/run-all.sh`
Expected: every gate passes - Python tests, pure QML tests, hosted QML tests, compile/lint, functional coverage. Investigate any failure before touching code; report the exact command, exit status and log excerpt.

- [ ] **Step 2: Re-check the Review Focus list by hand**

For each line in Review Focus, confirm a test exists and passes (Tasks 1, 2, 4, 6, 8).

- [ ] **Step 3: Commit the design doc**

```bash
git add docs/superpowers/specs/2026-12-23-search-keyboard-and-tabs-design.md
git commit -m "docs(search): design for search keyboard fixes and new tabs"
```
