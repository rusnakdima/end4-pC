# Search keyboard fixes, tab display and Emoji/Clipboard/Settings tabs

Date: 2026-12-23
Status: proposed
Components:
`modules/ii/windowSwitcher/WindowSwitcher.qml`,
`modules/ii/overview/SearchBar.qml`,
`modules/ii/overview/SearchWidget.qml`,
`modules/ii/overview/CategoryTabs.qml`,
`services/LauncherSearch.qml`,
`modules/common/functions/LauncherTabs.js`,
`modules/common/Config.qml`,
`modules/ii/settings/pages/SpotlightConfig.qml`

## Intent

Friction points reported while using the shell:

1. **Pinned window switcher swallows shortcuts.** Pinning (Ctrl+Alt+Tab or
   Ctrl+Alt+`) force-focuses the search field, and the deck's G / M / + / -
   shortcuts are ignored whenever the field has focus. The user wants to
   keep those shortcuts and enter search deliberately with `Ctrl+K`.
2. **Arrow keys can't place the cursor in the launcher field.** Left/Right in
   the global-search input are intercepted and switch category tabs instead
   of moving the text cursor. Tab switching should move to a dedicated
   keybind.
3. **Missing Emojis / Clipboard tabs, crowded strip.** Both sources already
   exist as prefix searches (`:` / `;`) but are not tab categories. With two
   more tabs the text labels already truncate ("Com...").
4. **Commands tab is a Settings list.** Settings pages are tagged `commands`,
   so the Commands tab shows only Settings matches; the "Run in terminal" row
   exists only for the `$` prefix. The user wants commands (and their
   execution) in the Commands tab, and Settings shown properly on their own.
5. **Empty result area is a blank block.** With zero matches the results
   area is a ~20 px empty strip; it looks like a broken height rather than
   "nothing found".

## Goals

- Pinned deck: pin keeps focus on the deck; `Ctrl+K` focuses the search
  field; `Ctrl+K` again returns focus to the deck. G / M / + / - keep
  working while the field is not focused.
- Launcher field: Left/Right move the text cursor. `Alt+Left` /
  `Alt+Right` switch category tabs while the field is focused.
- Emojis and Clipboard become real tab categories, enabled by default,
  with settings toggles. Clicking their tab inserts the `:` / `;` prefix
  into the field (replacing any other single-character search prefix).
- Tabs render icon + label; the label hides (icon-only pill) when the row
  is too narrow to show every label legibly. Adaptive compact mode for
  mobile is future work, not part of this change.
- Settings results get their own `settings` category and tab; the Commands
  tab no longer contains them. A non-empty query in the Commands tab always
  offers a `Run "<query>" in terminal` row.
- Empty results show an explicit "No results found" row instead of a
  blank strip.

## Non-goals

- No change to the unpinned hold-Alt deck, its cycling or its commit path.
- No change to the window-filter matching logic (`WindowSearch.js`).
- No inline command output: "Run" opens the configured terminal and
  executes there, exactly like the existing Run row.
- No change to Waffle start-menu results; it keeps using
  `LauncherSearch.results` and its own prefix-based tag strip.
- No new search prefix characters, no change to where prefixes are defined.
- No mobile/compact layout mode.
- No new translation keys where an existing string fits; new labels that
  do not exist yet ("Settings" exists; check "Run" and "No results found")
  must be added to `translations/en_US.json` and counted in the translation
  pin test if needed.

## Anti-goals (what failure would look like)

- Pinning no longer allows typing at all, because `Ctrl+K` is unreachable or
  the field can't keep focus.
- Alt+Left/Right in the field still moves the cursor instead of the tab, or
  the plain arrows still switch tabs.
- Emoji/Clipboard tab click produces a prefix but no results (tab and prefix
  disagreeing), or breaks the `;`/`:` behaviour in Waffle.
- Settings become unreachable from global search when their category is
  disabled or the tab is off-screen.
- The Run row executes an empty string, or the Commands tab still lists
  Settings pages.
- The empty state flashes while the 200 ms result debounce is still running,
  or stays visible while results exist.
- Any of the pinned Tab/Esc/Enter behaviours from the 2026-12-14 design
  regress.

## Constraints

- QML only, plus the pure helper `LauncherTabs.js`. Quickshell shell.
- `LauncherSearch.qml` is in `tests/coverage-exemptions.txt`; new pure logic
  in `LauncherTabs.js` needs a Python test.
- Existing tests must keep passing or be updated deliberately:
  `test_launcher_tabs_*.py`, `test_search_zone_navigation_wiring.py`,
  `test_escape_wiring.py`, `test_prefix_settings_wiring.py`,
  `tests/shell-tests/tst_CategoryTabs.qml`, translation pin test.
- Verification: `tests/qml-compile-check.sh` on every changed QML file,
  `tests/run-qml-tests.sh`, and the Python tests touched by the change.
- The layered config keeps a user override; a user who already saved
  `search.tabs.enabledCategories` must toggle new categories in Settings
  (the toggles are added for exactly that).

## Approaches considered

1. **Pinned switcher focus**
   - **A (chosen):** pin focuses the deck; `Ctrl+K` enters/leaves the field.
     Matches the user's mental model: shortcuts stay live, search is explicit.
   - B: keep auto-focus but let Alt-modified G/M through even when the field
     has focus. Smaller diff, but the field still owns plain keys and the
     "Type to search" model the user is trying to escape stays.
2. **Launcher tab keybind**
   - **Alt+Left/Right (chosen, user):** arrow-with-modifier reads as "move
     the thing", plain arrows stay text cursor.
   - Ctrl+Tab / Ctrl+Shift+Tab: browser-familiar and free, but `Ctrl+Tab`
     currently doubles as "apply highlighted result" (Zone design), so it
     would need re-homing.
   - Ctrl+Left/Right: would sacrifice word-jump in the field.
3. **Emoji/Clipboard tab behaviour**
   - **Insert prefix on click (chosen, user):** consistent with the existing
     prefix engine and with Waffle's tag strip; the tab and the field agree.
   - Implicit prefix (tab filters as if prefix typed): cleaner field text,
     but two code paths for the same sources and the field no longer shows
     what is being searched.
   - Filter-only (no prefix): useless, the sources never run without it.
4. **Tab display**
   - **Icon + label, label hides when tight (chosen, user):** keeps names
     readable while they fit.
   - Icon only: most compact, but loses discoverability.
   - Text with a scrolling strip: hides tabs off-screen.
5. **Commands vs Settings**
   - **Split categories, always offer Run (chosen, user):** Settings get
     their own tab, the Commands tab becomes action-oriented, and the typed
     text is always runnable there.
   - Keep Settings listed and append a Run row: smallest diff, but the tab
     stays a Settings list.
   - Drop Settings from Commands without a replacement tab: loses Settings
     results entirely.

## Decisions

### A. Pinned window switcher: Ctrl+K owns search focus

In `WindowSwitcher.qml`:

- `onLockedChanged`: pinning calls `stage.forceActiveFocus()` (was
  `searchField.forceActiveFocus()`); unpinning clears `searchField.text`
  and focuses the stage, as today.
- `focusRetry.onTriggered`: always `stage.forceActiveFocus()` (was
  field-when-locked).
- Stage `Keys.onPressed`: new branch - `Ctrl+K` while `root.locked` calls
  `searchField.forceActiveFocus()`.
- Search field `Keys.onPressed`: `Ctrl+K` returns focus to the stage.
  Existing forwarding (Up/Down/Left/Right step the deck, Tab is swallowed,
  Enter commits, Esc clears-or-cancels) is unchanged.
- The `!searchField.activeFocus` guards on G/M/+/- are unchanged; they now
  hold after pinning because the field no longer grabs focus.
- Footer hint while pinned: `Type` / `search` becomes `Ctrl K` / `search`.

### B. Launcher field: arrows edit text, Alt+arrows switch tabs

In `SearchBar.qml` `Keys.onPressed`:

- Tab/Backtab forwarding is unchanged.
- Up/Down forwarding is unchanged.
- Left/Right are forwarded only with `AltModifier`; plain Left/Right are
  left to the TextField (cursor movement).
- `SearchWidget.handleArrowKey` is unchanged, so it still serves the
  wrapper-level handler (field not focused) and the new Alt+arrow path.

In `SearchWidget.qml` the wrapper-level `Keys.onPressed` keeps its current
arrow-to-tabs behaviour for when the field is not focused.

### C. Emojis, Clipboard and Settings tabs, with icons

Categories:

- `LauncherTabs.js`: add `emojis`, `clipboard` and `settings` to
  `categoryOrder` (after `commands`). `isValidCategory` then accepts them.
  `settings:` maps to `settings` instead of `commands`; `cmd:`/`commands:`
  stay `commands`.
- `LauncherSearch.qml`: tag the emoji results `emojis`, the clipboard
  results `clipboard` (both currently `commands`, both keep
  `explicitPrefix: true`), and the Settings factories `settings` (currently
  `commands`). All-tab caps gain `emojis: 2`, `clipboard: 2`, `settings: 3`.
- `Config.qml`: `search.tabs.enabledCategories` default becomes
  `["apps", "links", "commands", "emojis", "clipboard", "folders", "media",
  "settings"]`.
- `CategoryTabs.qml`: icon per category (reuse the symbol mapping already
  in `SearchBar`'s `searchPrefixType`: apps `apps`, links `travel_explore`,
  commands `terminal`, emojis `add_reaction`, clipboard
  `content_paste_search`, folders `folder_open`, media `play_circle`,
  settings `settings`, all `search`). Each pill shows icon + label; when the
  available width cannot fit every label above a minimum width, all labels
  hide and the pills become icon-only. Exact threshold is the builder's.
- Clicking Emojis/Clipboard calls `LauncherSearch.ensurePrefix(prefix)`
  and then `LauncherSearch.setActiveCategory(id)` so tab and prefix agree.
  Other tabs keep the plain `setActiveCategory`.
- `SpotlightConfig.qml`: `ConfigSwitch` rows for "Emojis", "Clipboard" and
  "Settings" wired through `setCategoryEnabled`, matching the existing
  category toggles.

**Additional call (mine, open to veto):** when the query starts with `:` or
`;` while tabbed search is active and that category is enabled, switch
`activeCategory` to the matching tab, mirroring the word-prefix behaviour
in `onQueryChanged`. This is what the empty-block report actually hit:
`:face` typed while the Apps tab was active returned nothing. Without it
the new empty state would say "No results" even though emoji results exist
in All.

### D. Commands tab: Settings split out, Run always offered

In `LauncherSearch.qml`:

- Settings factories are tagged `settings`, not `commands` (see C).
- `commandFactory` (the existing `Run` row) is pushed when
  `startsWithShellCommandPrefix || completionActive` **or**
  `root.activeCategory === "commands"` with a non-empty trimmed query.
  In the All tab the plain-text Run row stays out, as today.
- The row's name keeps `StringUtils.cleanPrefix(resultQuery, "$")`, so a
  `$` prefix still shows the bare command.
- Recent shell-history command results keep their `commands` category.

### E. Empty results state

In `SearchWidget.qml`:

- The results `ListView` is visible only when `appResults.count > 0`.
- A new empty row (Material symbol `search_off` + `Translation.tr("No
  results found")`) is visible when `root.showResults && appResults.count
  === 0 && !debounceTimer.running` - the debounce guard prevents flashing
  between keystroke and the 200 ms recompute.
- `resultsWrapper.implicitHeight` uses the empty row's height when empty,
  the existing `Math.min(600, contentHeight + margins)` otherwise.
- The separator above the area stays visible while `showResults`.

## Left to builder

- Exact empty-row height/padding and icon size (follow `SearchItem`
  metrics; keep the widget's rounded silhouette).
- The label-hiding threshold for the tab pills and whether the decision is
  per-row or per-tab.
- Whether the "Ctrl K" footer cap is shown only while locked (recommended:
  yes, same condition as the field row).
- Cursor placement after a tab click inserts a prefix (recommended: end of
  text, via the existing `ensurePrefix` + Synchronizer path).
- Tab order in the strip once Settings exists (recommended: keep the
  `enabledCategories` order, Settings last).
- Test shape: update `tst_CategoryTabs.qml` label expectations; extend the
  Python wiring tests for the new categories, Alt+arrow forwarding and the
  Run-row condition; static assertions are acceptable for the switcher
  focus policy since the deck has no hosted QML test harness.

## Approval

Pending.
