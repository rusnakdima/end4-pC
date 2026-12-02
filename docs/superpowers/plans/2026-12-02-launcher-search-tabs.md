# Launcher Search Tabs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Split the ii Overview global search into All / Apps / Links / Commands / Folders / Media tabs with Windows-style `type:` prefixes, source management in Settings, and local media search.

**Architecture:** Result factories in `LauncherSearch` are tagged with stable category IDs; a pure JS helper parses prefixes and selects/caps tab results; the engine exposes `tabResults` and a `prefixConsumed` signal while leaving `results` untouched for Waffle. The ii widget draws a thin tab strip; a Python helper adds on-demand `fd`-based media search.

**Tech Stack:** Quickshell/QML 6, QtQuick TestCase + qmltestrunner, Python 3 stdlib + pytest/unittest, existing hosted shell tests.

**Spec:** `docs/superpowers/specs/2026-12-02-launcher-search-tabs-design.md`

## Global Constraints

- `resultsLimit` stays **15**; do not change `computeAllResults()`'s source ordering or execution semantics.
- Waffle start menu is untouched: it keeps using `LauncherSearch.results` and must never see a consumed prefix or local media injected into that list.
- `services/LauncherSearch.qml` is in `tests/coverage-exemptions.txt`; the new `LauncherTabs.js` needs `tst_launcher_tabs.qml`, and new Python helper code needs its own test file.
- `tests/shell-tests/tst_translation.qml` pins the English key count (**1965** today, while `translations/en_US.json` has **2001** — pre-existing drift). Update `translations/en_US.json` and every locale file, then set the pin to the measured post-change count.
- No new runtime dependencies: Python 3 stdlib and existing `fd` only.
- Do not touch the unrelated uncommitted `install.sh`, `install-system.sh` and `scripts/tui/` work.
- Existing symbol prefixes (`>`, `$`, `/`, `?`, `=`, `;`, `:`, `.`, `<`), Tab completion, and arrow/Enter selection behavior stay unchanged.

## Review Focus

- **Typing `apps:fire` in ii global search:** prefix consumed, Apps tab selected, input shows `fire` — pinned in Task 4 (`prefix_is_consumed…`) and Task 5 (`onPrefixConsumed` wiring).
- **Typing `apps:fire` in Waffle:** no prefix consumption, no tab change, unchanged results — pinned in Task 4 (`prefix_ignored_when_tabbed_search_inactive`).
- **Links in All:** with browser history enabled, All never shows links unless `linksInAll` is true — pinned in Task 3 (`test_all_excludes_links_by_default`).
- **Media flood:** many media matches must not push apps out of the first 15 — pinned in Task 3 (`test_caps_priority_and_global_limit`).
- **Disabled category:** turning Media off in Settings hides its tab, removes its results from All, and makes `media:` a no-op — pinned in Task 1 (config/UI wiring), Task 3 (`test_disabled_category_removed`) and Task 4 (`test_prefix_ignored_for_disabled_category`).

---

### Task 1: Config schema and Settings UI

**Files:**
- Modify: `modules/common/Config.qml:1012-1043`
- Modify: `modules/ii/settings/pages/SpotlightConfig.qml:18-54` (add a section after Spotlight)
- Test: `tests/test_launcher_tabs_config.py` (new)

**Interfaces:**
- Consumes: existing `Config.options.search.omni.*` flags and `ConfigTextArea` / `ConfigSwitch` / `ContentSection` / `GroupedList` widgets.
- Produces: `Config.options.search.tabs.defaultCategory: string = "all"`, `enabledCategories: list<string> = ["apps","links","commands","folders","media"]`, `linksInAll: bool = false`, `media.folders: list<string> = []`.

- [ ] **Step 1: Write the failing static wiring test**

`tests/test_launcher_tabs_config.py` (unittest, `source(path)` reads from `REPO = Path(__file__).resolve().parents[1]`):
- `test_config_exposes_tab_options`: `Config.qml` contains `property JsonObject tabs`, `property string defaultCategory: "all"`, `property list<string> enabledCategories: ["apps", "links", "commands", "folders", "media"]`, `property bool linksInAll: false`, and `property list<string> folders: []`.
- `test_settings_has_search_content_section`: `SpotlightConfig.qml` contains `Translation.tr("Search content")`, binds at least one `ConfigSwitch` to `Config.options.search.tabs.linksInAll`, and contains a field bound to `Config.options.search.tabs.defaultCategory`.
- `test_settings_exposes_existing_omni_flags`: `SpotlightConfig.qml` contains `Config.options.search.omni.enableBrowserHistory`, `enableDirectUrl`, `enableFileSearch` and `enableSpotify`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m pytest tests/test_launcher_tabs_config.py -q`
Expected: FAIL on all three assertions.

- [ ] **Step 3: Add the config object and the Settings section**

In `Config.qml`, insert a `JsonObject tabs` inside `search` with the exact four properties from Interfaces. In `SpotlightConfig.qml`, add a `ContentSection { title: Translation.tr("Search content") … GroupedList { … } }` containing: five `ConfigSwitch` rows writing category IDs into `enabledCategories` (copy/rewrite the array on toggle), a `ConfigSwitch` for `linksInAll`, a `ConfigTextArea` for `defaultCategory` (values `all|apps|links|commands|folders|media`), a `ConfigTextArea` for comma-separated `tabs.media.folders`, and `ConfigSwitch` rows for the four existing `omni` flags. Use `checked/onCheckedChanged` and `value/onValueChanged` patterns already used in this file. Add no new widgets or config mechanism.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m pytest tests/test_launcher_tabs_config.py -q`
Expected: PASS (3 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/common/Config.qml modules/ii/settings/pages/SpotlightConfig.qml tests/test_launcher_tabs_config.py
git commit -m "feat(search): add tab sources config and settings controls"
```

---

### Task 2: Local media search helper

**Files:**
- Modify: `scripts/super_menu_helper.py` (add helpers near `search_files()` at line 347; add CLI branch near line 968)
- Test: `tests/test_super_menu_media_search.py` (new)

**Interfaces:**
- Consumes: `HOME`, `shutil.which`, `subprocess.check_output`, `make_file_entry(path)` (existing helper members).
- Produces: `MEDIA_IMAGE_EXTENSIONS`, `MEDIA_VIDEO_EXTENSIONS`, `MEDIA_AUDIO_EXTENSIONS` (module-level sets), `xdg_media_folders() -> list[str]`, `media_search(query: str, folders: list[str] | None = None, limit: int = 12) -> list[dict]`. Each dict: `{path, name, is_dir: False, comment, verb: "Open", kind: "image"|"video"|"audio"}`. CLI: `media-search <query> <folders-json> <limit>` prints `json.dumps(..., ensure_ascii=False)`.

- [ ] **Step 1: Write the failing Python tests**

`tests/test_super_menu_media_search.py` uses the same `importlib.util.spec_from_file_location` loader as `tests/test_super_menu_completion.py`. In `setUp`, create a temp root with `Pictures/photo.png`, `Videos/clip.mp4`, `Music/song.mp3` and `Pictures/notes.txt`; patch `helper.HOME` to that root; restore in `tearDown`. Assertions:
- `test_kind_by_extension`: `media_search("photo")` → one result with `kind == "image"`; `media_search("clip")` → `video`; `media_search("song")` → `audio`; `notes.txt` never appears.
- `test_query_match_and_empty_query`: `media_search("pho")` finds `photo.png`; `media_search("")` returns `[]`.
- `test_explicit_folders`: `media_search("photo", folders=[str(pictures)], limit=5)` finds it; a folder with no match returns `[]`.
- `test_limit_and_dedupe`: add eight images with common prefix, `limit=3` → exactly 3 unique paths.
- `test_fallback_without_fd`: patch `helper.shutil.which` to return `None`, assert the same single result is found via the walk fallback.
- `test_main_dispatch`: with `sys.argv = ["super_menu_helper.py", "media-search", "photo", "[]", "5"]`, capture stdout and assert it equals `json.dumps(helper.media_search("photo", [], 5), ensure_ascii=False)`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m pytest tests/test_super_menu_media_search.py -q`
Expected: FAIL — `AttributeError: module 'super_menu_helper' has no attribute 'media_search'`.

- [ ] **Step 3: Implement the helper**

Define the three extension sets; `xdg_media_folders()` reads `~/.config/user-dirs.dirs` (keys `XDG_PICTURES_DIR`, `XDG_VIDEOS_DIR`, `XDG_MUSIC_DIR`, with `$HOME` expansion) and falls back to `HOME/Pictures`, `HOME/Videos`, `HOME/Music`, `HOME/Downloads` for missing entries; when `folders` is `None` or empty, `media_search` uses `xdg_media_folders()`. Preferred path: `fd --follow --type f --max-depth 4 --max-results <limit> --color never -i <query>` plus one `--extension` argument per extension, then the folder paths, `text=True`, `stderr=DEVNULL`, `timeout=1.5`. Fallback: `os.walk` capped at depth 4, matching extensions and case-insensitive substring of query in the basename. Dedupe by normalized path and truncate to `limit`. Build each entry from `make_file_entry(path)` with `comment = f"{path} — Open with default app"`, `verb = "Open"`, `is_dir = False`, `kind` from its extension. Match on basename only.

- [ ] **Step 4: Add the CLI branch**

In `main()`, add `elif cmd == "media-search":` that parses `arg2` as JSON (default `[]` on error), parses `arg3` as int with default 12, and prints `json.dumps(media_search(arg, folders, limit), ensure_ascii=False)`.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `python3 -m pytest tests/test_super_menu_media_search.py -q`
Expected: PASS (6 tests).

- [ ] **Step 6: Commit**

```bash
git add scripts/super_menu_helper.py tests/test_super_menu_media_search.py
git commit -m "feat(search): add local media search helper"
```

---

### Task 3: Pure prefix parsing and result selection

**Files:**
- Create: `modules/common/functions/LauncherTabs.js`
- Test: `modules/common/functions/tst_launcher_tabs.qml` (new)

**Interfaces:**
- Consumes: nothing.
- Produces: `LauncherTabs.parsePrefix(query: string) -> {category: string, query: string, matched: bool}`; `LauncherTabs.isValidCategory(category: string) -> bool`; `LauncherTabs.selectTabResults(factories: array, category: string, caps: object, enabled: array, limit: int) -> array`. `caps` is `{apps:int, commands:int, folders:int, media:int, links:int}`; entries in `factories` carry a `category` string. Returned array preserves input order.

- [ ] **Step 1: Write the failing qmltestrunner test**

`modules/common/functions/tst_launcher_tabs.qml` — `import QtQuick; import QtTest; import "LauncherTabs.js" as LauncherTabs`, `TestCase { name: "LauncherTabs"; when: true }`. Fixture: six factories `{category: id, name: id}` for `apps` (×8), `commands` (×8), `folders` (×8), `media` (×8), `links` (×8), each a plain object with a `category` field. Add:
- `test_prefix_consumed`: `parsePrefix("apps:fire")` → `matched true`, `category "apps"`, `query "fire"`.
- `test_prefix_aliases`: `web:` → `links`, `files:` → `folders`, `commands:` and `settings:` → `commands`.
- `test_no_prefix`: `parsePrefix("nvim")` → `matched false`, `query "nvim"`.
- `test_empty_remainder`: `parsePrefix("media:")` → `query ""`, `matched true`.
- `test_all_excludes_links_by_default`: `selectTabResults(fixture, "all", caps, allCategories, 15)` → no `links` entries, and the first entry is `apps`.
- `test_caps_priority_and_global_limit`: caps `{apps:6,commands:3,folders:3,media:3,links:2}`, `linksInAll` represented by caps.links = 2, `limit 15`; assert `<= 15`, apps count 6, commands 3, folders 3, media 3, links 0 (dropped at the 15 cap).
- `test_dedicated_tab_uses_full_limit`: `selectTabResults(fixture, "apps", caps, allCategories, 15)` → 8 apps entries.
- `test_disabled_category_removed`: `enabled = ["apps"]`, category `"all"` → only apps entries.
- `test_invalid_category`: `isValidCategory("nope") === false`, `isValidCategory("media") === true`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions/tst_launcher_tabs.qml`
Expected: FAIL — module `"LauncherTabs.js"` not found.

- [ ] **Step 3: Implement the pure module**

`parsePrefix` uses one anchored regex over aliases: `apps`, `links|web`, `cmd|command|commands|settings`, `folders|files`, `media`, with `\s*` after the colon; returns the trimmed remainder. `isValidCategory` checks the five IDs plus `"all"`. `selectTabResults` first keeps entries whose `category` is in `enabled` and, for a non-`all` category, equal to it; for `"all"`, walks categories in order apps → commands → folders → media → links, taking at most `caps[id]` from each and stopping at `limit`; for a dedicated tab, takes up to `limit`; uses defensive `Number(...)`/`Array.isArray(...)` coercion and returns plain objects unchanged (do not call them).

- [ ] **Step 4: Run the test to verify it passes**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions/tst_launcher_tabs.qml`
Expected: PASS (9 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/common/functions/LauncherTabs.js modules/common/functions/tst_launcher_tabs.qml
git commit -m "feat(search): add pure tab prefix and result selection helpers"
```

---

### Task 4: Engine integration in LauncherSearch

**Files:**
- Modify: `services/LauncherSearch.qml:19-36,113-128,410-526,606-1199`
- Test: `tests/shell-tests/tst_launcher_search.qml` (extend)

**Interfaces:**
- Consumes: `LauncherTabs.parsePrefix`, `LauncherTabs.selectTabResults`, `LauncherTabs.isValidCategory` (Task 3); `media-search` CLI (Task 2); `Config.options.search.tabs.*` (Task 1).
- Produces: `activeCategory: string`, `tabbedSearchActive: bool`, `tabResults: list<var>`, `mediaSearchResults: var`, `categoryCaps: object`, `prefixConsumed(string text)` signal, `setActiveCategory(string)`, `setTabbedSearchActive(bool)`, `resetCategory()`.

- [ ] **Step 1: Write the failing hosted tests**

Append to `tests/shell-tests/tst_launcher_search.qml`; reset `query`, `tabbedSearchActive`, `activeCategory` in each test teardown pattern:
- `test_prefix_is_consumed_and_emits`: `tabbedSearchActive = true`; record `prefixConsumed` via a `SignalSpy` or a local `property string lastPrefix` set by `Connections`; set `query = "apps:fire"`; compare `activeCategory` to `"apps"`, `query` to `"fire"`, `lastPrefix` to `"fire"`.
- `test_prefix_ignored_when_tabbed_search_inactive`: `tabbedSearchActive = false`; `query = "apps:fire"`; compare `activeCategory` to `"all"` and `query` to `"apps:fire"`.
- `test_prefix_ignored_for_disabled_category`: `tabbedSearchActive = true`; set `Config.options.search.tabs.enabledCategories = ["apps"]`; `query = "media:cat"`; compare `query` to `"media:cat"` and `activeCategory` to `"all"`; restore the default list.
- `test_reset_category_returns_to_default`: set `activeCategory = "media"`, call `resetCategory()`, compare to `Config.options.search.tabs.defaultCategory`.
- `test_tab_results_are_category_filtered`: `query = "fire"`; wait for `resultQuery`; set `activeCategory = "apps"`; `verify(tabResults.length <= resultsLimit)`; for each entry, `compare(entry.category, "apps")`.
- `test_results_list_stays_unfiltered`: with the same query, `verify(LauncherSearch.results.length > 0)` and `verify(LauncherSearch.tabResults.length <= LauncherSearch.results.length)`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml bash tests/run-shell-tests.sh`
Expected: FAIL — `activeCategory`, `tabbedSearchActive`, `tabResults` undefined.

- [ ] **Step 3: Implement engine state, parsing and tab result list**

In `services/LauncherSearch.qml`: import `LauncherTabs.js`; add the Interfaces properties, `signal prefixConsumed(string text)`, and `property var categoryCaps: ({apps:6, commands:3, folders:3, media:3, links: Config.options.search.tabs.linksInAll ? 2 : 0})`. Implement `setActiveCategory()` (validate via `LauncherTabs.isValidCategory` and `enabledCategories`), `setTabbedSearchActive(bool)`, `resetCategory()` (falls back to default or `"all"` when the default is disabled). In `onQueryChanged`, when `tabbedSearchActive && !internalPrefixUpdate`, call `LauncherTabs.parsePrefix`, and on match with an enabled category set `activeCategory`, guard `internalPrefixUpdate` while assigning the remainder to `root.query`, emit `prefixConsumed(remainder)`, and return. Move `resultStats.computations++` out of `computeAllResults()` into `onResultQueryChanged` (once per debounced query, **not** `onQueryChanged`) so the two result builders do not double-count and the existing "double change within debounce computes once" test still passes; keep `lastQuery` tracking and the math-result non-counting behavior. Add `buildTabResults()` that calls `computeAllResults({includeMedia: true})`, passes the factories through `LauncherTabs.selectTabResults(...)` with `activeCategory`, `enabledCategories`, `categoryCaps` and `resultsLimit`, instantiates each remaining entry (factories via `factory()`, already-created objects unchanged), and exposes it as `tabResults`. Leave `buildResults()` and `results` exactly as they are.

- [ ] **Step 4: Tag every result with a stable category**

In `computeAllResults()`, set `.category` on the factory or object for each source: `apps` for App results; `links` for `domainResultObject`, `webSearchFactory` and smart-suggestion entries of type `browser_url`/`url`/`search`; `commands` for `commandFactory`, `mathFactory`, settings results, launcher actions, keybinds, emoji, symbols, clipboard and AI; `folders` for the `/` file-search factories; `media` for Spotify `p`/`q` branches. For early-return branches that create objects directly (`AI`, `Spotify`), set `category` on the object literal instead of the factory. Do not change the order in which sources are pushed.

- [ ] **Step 5: Wire the media process**

Add `mediaSearchProc` / `mediaSearchTimer` mirroring `fileSearchProc`: command `["python3", root.helperScriptPath, "media-search", q, JSON.stringify(Config.options.search.tabs.media.folders), "12"]`, `stdout: SplitParser` setting `mediaSearchResults` with a query guard. Trigger only when `tabbedSearchActive`, `query.length > 0`, and (`activeCategory === "media"` or `activeCategory === "all"` with `enabledCategories.includes("media")`); clear on empty query or when tabbed search is inactive. In the `includeMedia` path of `computeAllResults()`, map `mediaSearchResults` into factories with `category = "media"`, `type` from `kind` (`Image`/`Video`/`Audio`), `verb: Translation.tr("Open")`, and `execute: () => Quickshell.execDetached(["xdg-open", path])`. Do not add these factories when `includeMedia` is false.

- [ ] **Step 6: Run the tests to verify they pass**

Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml bash tests/run-shell-tests.sh`
Expected: PASS with no failures for `tst_launcher_search.qml`; existing tests (debounce count, math-result non-counting, completion) still pass.

- [ ] **Step 7: Commit**

```bash
git add services/LauncherSearch.qml tests/shell-tests/tst_launcher_search.qml
git commit -m "feat(search): add categorized tab results and prefix parsing engine"
```

---

### Task 5: Tab strip and input write-back

**Files:**
- Create: `modules/ii/overview/CategoryTabs.qml`
- Modify: `modules/ii/overview/SearchWidget.qml:266-386`
- Modify: `modules/ii/overview/SearchBar.qml:76-99`
- Test: `tests/test_launcher_tabs_wiring.py` (new)

**Interfaces:**
- Consumes: `LauncherSearch.activeCategory`, `setActiveCategory`, `tabbedSearchActive`, `setTabbedSearchActive`, `resetCategory`, `prefixConsumed` (Task 4); `Config.options.search.tabs.enabledCategories` (Task 1).
- Produces: `CategoryTabs` component; the ii results view bound to `LauncherSearch.tabResults`; `SearchBar` text updated from `prefixConsumed`.

- [ ] **Step 1: Write the failing static wiring test**

`tests/test_launcher_tabs_wiring.py` (unittest, same `source()` helper as Task 1):
- `test_strip_present`: `SearchWidget.qml` contains `CategoryTabs` and `categoryTabs`; `CategoryTabs.qml` contains `LauncherSearch.setActiveCategory(` and `LauncherSearch.activeCategory`.
- `test_results_bound_to_tab_results`: `SearchWidget.qml` contains `LauncherSearch.tabResults` and does not bind the results view to `LauncherSearch.results` (allow the literal string in comments only via a targeted assertion on `resultModel.values =`).
- `test_tabbed_search_lifecycle`: `SearchWidget.qml` contains `LauncherSearch.setTabbedSearchActive(true)` and `LauncherSearch.resetCategory()`.
- `test_prefix_write_back`: `SearchBar.qml` contains `onPrefixConsumed` and assigns `searchInput.text =`.
- `test_no_tab_key_handling_added`: `CategoryTabs.qml` does not contain `Qt.Key_Tab`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m pytest tests/test_launcher_tabs_wiring.py -q`
Expected: FAIL on all five assertions.

- [ ] **Step 3: Implement the tab strip**

`CategoryTabs.qml`: `RowLayout` with spacing, a `Repeater` over `Config.options.search.tabs.enabledCategories`, each delegate a pill `Rectangle` + `Text` using `Appearance.colors`/`Appearance.font.pixelSize.small`, label from `labelFor(id)` returning `Translation.tr("All"|"Apps"|"Links"|"Commands"|"Folders"|"Media")`, selected color when `LauncherSearch.activeCategory === modelData`, and a `MouseArea` calling `LauncherSearch.setActiveCategory(modelData)` plus `root.focusSearchInput()` via an exposed signal/function. `Layout.fillWidth: true`; no `Qt.Key_Tab` handling.

- [ ] **Step 4: Wire the widget and the input**

In `SearchWidget.qml`, insert `CategoryTabs { id: categoryTabs; visible: GlobalStates.overviewOpen }` between `SearchBar` and `CompletionStrip`; change both `resultModel.values = LauncherSearch.results…` assignments to `LauncherSearch.tabResults…`; extend the existing `Connections { target: GlobalStates }` block (the preview-reset one) with an `onOverviewOpenChanged` handler calling `LauncherSearch.setTabbedSearchActive(GlobalStates.overviewOpen)` and, on close, `LauncherSearch.resetCategory()`. In `SearchBar.qml`, add `Connections { target: LauncherSearch; function onPrefixConsumed(text) { searchInput.text = text; searchInput.cursorPosition = text.length } }`; keep `onTextChanged: LauncherSearch.query = text` unchanged.

- [ ] **Step 5: Run the test to verify it passes**

Run: `python3 -m pytest tests/test_launcher_tabs_wiring.py -q`
Expected: PASS (5 tests).

- [ ] **Step 6: Commit**

```bash
git add modules/ii/overview/CategoryTabs.qml modules/ii/overview/SearchWidget.qml modules/ii/overview/SearchBar.qml tests/test_launcher_tabs_wiring.py
git commit -m "feat(search): add global search tab strip and prefix write-back"
```

---

### Task 6: Translation keys and count pin

**Files:**
- Modify: `translations/*.json` (all locales; English value as fallback for missing keys)
- Modify: `tests/shell-tests/tst_translation.qml:71-95`

**Interfaces:**
- Consumes: `Translation.tr(...)` calls added in Tasks 1 and 5.
- Produces: all new keys present in every locale file; the count pin equals the actual `Object.keys(Translation.translations).length`.

- [ ] **Step 1: Add the missing keys**

Add only keys absent from `translations/en_US.json`: `Links`, `Folders`, `Video`, `Search content`, `Default tab`, `Include links in All`, `Media folders`, `Browser history`, `Direct links`, `File search`, plus `Apps`/`Commands`/`Media`/`All` where already present (do not duplicate). Mirror them into every other `translations/*.json` with the English value; reuse existing translations where a key already exists.

- [ ] **Step 2: Measure the count and update the pin**

Run: `QUICKSHELL_TEST_FILES=tst_translation.qml bash tests/run-shell-tests.sh`
Read the reported actual key count from the failure. Replace every `1965` at lines 73–74, 83, 90 and 95 with that number and refresh the comment on line 71. This also absorbs the pre-existing 1965→2001 drift; report it as pre-existing in the final summary.

- [ ] **Step 3: Run the test to verify it passes**

Run: `QUICKSHELL_TEST_FILES=tst_translation.qml bash tests/run-shell-tests.sh`
Expected: PASS with `failed=0` for `tst_translation.qml`.

- [ ] **Step 4: Commit**

```bash
git add translations tests/shell-tests/tst_translation.qml
git commit -m "i18n(search): add tab labels and refresh translation count"
```

---

### Task 7: Full verification

**Files:** none (verification only).

- [ ] **Step 1: Python suites**

Run: `python3 -m pytest tests/test_launcher_tabs_config.py tests/test_super_menu_media_search.py tests/test_launcher_tabs_wiring.py tests/test_super_menu_completion.py tests/test_launcher_completion_wiring.py -q`
Expected: all PASS.

- [ ] **Step 2: Pure QML tests**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions -functions`
Expected: no failures, including `tst_launcher_tabs.qml`.

- [ ] **Step 3: Hosted shell suite**

Run: `bash tests/run-shell-tests.sh`
Expected: no new failures; known pre-existing baseline failures (`tst_bar_content`, `tst_thumbnail_image`) may remain.

- [ ] **Step 4: QML compile check**

Run: `bash tests/qml-compile-check.sh`
Expected: PASS for all changed QML files.

- [ ] **Step 5: Functional coverage**

Run: `bash tests/functional-coverage.sh`
Expected: no new UNMAPPED entries; `LauncherTabs.js` is covered by `tst_launcher_tabs.qml`.

- [ ] **Step 6: Commit verification-driven fixes, if any**

```bash
git add -A
git commit -m "test(search): verify global search tab gates"
```

Omit this step if no fixes were needed.
