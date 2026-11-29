# Launcher Tab Completions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add terminal-style command/path completion (max 5 suggestions, Tab to accept) to both launcher surfaces, driven by one shared engine.

**Architecture:** A new `complete` subcommand in `scripts/super_menu_helper.py` returns JSON completions for the current input token; `services/LauncherSearch.qml` debounces the query into that process, exposes `completions` and `acceptCompletion()`, and uses a pure JS helper for token replacement. The ii Overview and Waffle start menu each render a thin suggestion strip and route Tab through the same API.

**Tech Stack:** Quickshell/QML 6, QtQuick TestCase + qmltestrunner, Python 3 stdlib + pytest, hosted tests via `tests/run-shell-tests.sh`.

**Spec:** `docs/superpowers/specs/2026-11-29-launcher-completions-design.md`

## Global Constraints

- `tests/shell-tests/tst_translation.qml:71-72` pins the `en_US` key count to **1874** — do not add `Translation.tr` strings; reuse existing `Command`, `File`, `Folder`.
- `services/LauncherSearch.qml` is in `tests/coverage-exemptions.txt:19`; the new JS helper needs its own `tst_*.qml` under `modules/common/functions/`.
- Both panel families must work: `Config.options.panelFamily` defaults to `"ii"`; `"waffle"` must also work.
- Python 3 standard library only. No new dependencies.
- Do not change `resultsLimit` (15), the results pipeline, or `$`/`/` command/file semantics.

## Review Focus

- Partially typed single command (`nvi`): Tab must replace the whole query with `nvim` — pinned in Task 3 hosted test and Task 1 Python test.
- Command with path argument (`nvim ~/Do`): Tab must preserve `nvim ` and complete only the last token — pinned in Task 1 and Task 2.
- More than five candidates: exactly 5 suggestions, no more — pinned in Task 1.
- Repeated Tab: cycles through suggestions from the original base query; a user edit resets the cycle — pinned in Task 3.
- No matches / empty query: Tab is a no-op, no strip shown, no crash — pinned in Task 3.
- Shell-command prefix (`$nvi`): the `$` is preserved after completion — pinned in Task 1 and Task 2.

---

### Task 1: Python completion source

**Files:**
- Modify: `scripts/super_menu_helper.py` (add `complete()` near `search_files()` at line 347; add `complete` branch in `main()` at line 776)
- Test: `tests/test_super_menu_completion.py` (new)

**Interfaces:**
- Consumes: `HOME`, `os.environ["PATH"]` (already module constants/imports).
- Produces: `complete(query: str, limit: int = 5) -> dict` returning
  `{"token": str, "start": int, "end": int, "prefix": str, "suggestions": [{"text": str, "display": str, "kind": "command"|"path"}]}`;
  `main()` dispatches CLI `complete <query>` by printing `json.dumps(complete(query))`.
  Module-level cache `_COMPLETION_PATH_CACHE: dict[str, list[str]]` keyed by the `PATH` string.

- [ ] **Step 1: Write the failing Python tests**

`tests/test_super_menu_completion.py`: load the helper with `importlib.util.spec_from_file_location("super_menu_helper", REPO / "scripts" / "super_menu_helper.py")`. In `setUp`, create a temp dir with executable files `nvim`, `nano`, `nmcli`, `notify-send` (mode `0o755`), set `os.environ["PATH"]` to that dir, patch `helper.HOME` to a temp home containing `Documents/`, and call `helper._COMPLETION_PATH_CACHE.clear()`. Restore both in `tearDown`.

Add tests with these exact assertions:
- `test_single_word_completes_whole_query`: `helper.complete("nvi")` → `token == "nvi"`, `start == 0`, `end == 3`, `prefix == ""`, suggestions texts `["nvim"]`.
- `test_last_token_only`: `helper.complete("nvim ~/Do")` → `token == "~/Do"`, `start == 5`, `end == 9`, all suggestions `kind == "path"`, first text `"~/Documents/"`.
- `test_at_most_five_suggestions`: add eight executables prefixed `nv`, assert `len(helper.complete("nv")["suggestions"]) == 5`.
- `test_shell_prefix_is_separate`: `helper.complete("$nvi")` → `prefix == "$"`, `start == 1`, suggestions texts `["nvim"]`.
- `test_no_match`: `helper.complete("zzzznotfound")["suggestions"] == []`.
- `test_empty_query`: `helper.complete("")["suggestions"] == []`.
- `test_main_dispatch`: with `sys.argv = ["super_menu_helper.py", "complete", "nvi"]`, capture stdout and assert `json.loads(out) == helper.complete("nvi")`.

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m pytest tests/test_super_menu_completion.py -q`
Expected: FAIL — `AttributeError: module 'super_menu_helper' has no attribute 'complete'`.

- [ ] **Step 3: Implement `complete()` and the CLI branch**

Implementation rules (signature and results are fixed by the tests):
- Token span: if the query has no whitespace, the token is the whole query; otherwise it is the text after the last whitespace character. `start` is that token's index, `end == len(query)`.
- If the token begins with `$`, set `prefix = "$"` and match against `token[1:]`; `start` then points at the first character after `$`. Otherwise `prefix = ""`.
- Command mode when the matched text does not start with `/`, `~`, or `.` and contains no `/`; otherwise path mode.
- Commands: scan every directory in `PATH` with `os.scandir`, keep names that are files, executable via `os.access(..., os.X_OK)`, and `startswith(matched.lower())`; exclude names equal to the matched text; dedupe, sort alphabetically. Cache the name list per `PATH` string in `_COMPLETION_PATH_CACHE`.
- Paths: expand `~` using `helper.HOME`, list the parent directory, keep child names starting with the partial basename (skip hidden names unless the partial starts with `.`), and rebuild the display as `~/...`, `./...`, or absolute. Append `/` for directories.
- Return commands first, then paths, truncated to `limit`.
- In `main()`, add `elif cmd == "complete": print(json.dumps(complete(arg), ensure_ascii=False))`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m pytest tests/test_super_menu_completion.py -q`
Expected: PASS (7 tests).

- [ ] **Step 5: Commit**

```bash
git add scripts/super_menu_helper.py tests/test_super_menu_completion.py
git commit -m "feat(launcher): add command/path completion source to helper"
```

---

### Task 2: Pure token-replacement helper

**Files:**
- Create: `modules/common/functions/LauncherCompletion.js`
- Test: `modules/common/functions/tst_launcher_completion.qml` (new)

**Interfaces:**
- Consumes: nothing.
- Produces: `replaceToken(query: string, completion: object) -> string`, where `completion` has `start: int`, `end: int`, `prefix: string`, `text: string`. Returns `query.slice(0, start) + prefix + text + query.slice(end)` with all values coerced to string/number defensively.

- [ ] **Step 1: Write the failing qmltestrunner test**

`modules/common/functions/tst_launcher_completion.qml` — `import QtQuick; import QtTest; import "LauncherCompletion.js" as Completion`, `TestCase { name: "LauncherCompletion"; when: true }`. Add:
- `test_whole_query`: `compare(Completion.replaceToken("nvi", {start:0, end:3, prefix:"", text:"nvim"}), "nvim")`
- `test_last_token_preserves_prefix_text`: `compare(Completion.replaceToken("nvim ~/Do", {start:5, end:9, prefix:"", text:"~/Documents/"}), "nvim ~/Documents/")`
- `test_shell_prefix_preserved`: `compare(Completion.replaceToken("$nvi", {start:1, end:4, prefix:"$", text:"nvim"}), "$nvim")`
- `test_trailing_text_preserved`: `compare(Completion.replaceToken("nv foo", {start:0, end:2, prefix:"", text:"nvim"}), "nvim foo")`

- [ ] **Step 2: Run the test to verify it fails**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions/tst_launcher_completion.qml`
Expected: FAIL — module `"LauncherCompletion.js"` not found.

- [ ] **Step 3: Implement `replaceToken`**

Create `modules/common/functions/LauncherCompletion.js` with exactly the signature above and defensive `Number(...)` / `String(...)` coercion. No other functions.

- [ ] **Step 4: Run the test to verify it passes**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions/tst_launcher_completion.qml`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/common/functions/LauncherCompletion.js modules/common/functions/tst_launcher_completion.qml
git commit -m "feat(launcher): add pure completion token replacement helper"
```

---

### Task 3: Shared completion engine in LauncherSearch

**Files:**
- Modify: `modules/common/Config.qml:1005-1035` (add `enableCompletions`)
- Modify: `services/LauncherSearch.qml:1-40` (import, properties, timer, process, API)
- Test: `tests/shell-tests/tst_launcher_search.qml` (extend)

**Interfaces:**
- Consumes: `LauncherCompletion.replaceToken` from Task 2; helper CLI `complete` from Task 1.
- Produces: `LauncherSearch.completions: var` (≤5 entries in the Task 1 JSON shape), `LauncherSearch.completionActive: bool`, `LauncherSearch.acceptCompletion(index = -1) -> string`, `LauncherSearch.resetCompletion() -> void`, `LauncherSearch.setCompletions(data) -> void` (slices to `completionLimit`), `Config.options.search.enableCompletions: bool`.

- [ ] **Step 1: Write the failing hosted tests**

Append to `tests/shell-tests/tst_launcher_search.qml`. Use a local `fixture` array with entries `{start:0,end:3,prefix:"",text:"nvim",display:"nvim",kind:"command"}` and `{start:0,end:3,prefix:"",text:"nano",display:"nano",kind:"command"}`, loaded via `LauncherSearch.setCompletions(fixture)`. Add:
- `test_accept_completion_replaces_whole_query`: set `query = "nvi"`, inject fixture, call `acceptCompletion()`, assert return `"nvim"` and `query === "nvim"`.
- `test_repeated_tab_cycles_from_base_query`: after the first accept, call `acceptCompletion()` again and assert `"nano"`; a third call returns `"nvim"`.
- `test_typed_query_resets_cycle`: after one accept, set `query = "nv"` (simulating user typing), inject fixture, call `acceptCompletion()`, assert `"nvim"` (not `"nano"`).
- `test_no_completions_is_noop`: call `setCompletions([])`, set `query = "xyz"`, assert `acceptCompletion() === "xyz"`.
- `test_completion_limit_is_five`: call `setCompletions([...ten entries...])`, assert `LauncherSearch.completions.length === 5` and `LauncherSearch.completionLimit === 5`.
- Set `LauncherSearch.query = ""` at the end of each test to avoid cross-test state.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml bash tests/run-shell-tests.sh`
Expected: FAIL — `acceptCompletion` and `completions` are undefined.

- [ ] **Step 3: Implement the engine**

In `services/LauncherSearch.qml`:
- Add `import "../modules/common/functions/LauncherCompletion.js" as LauncherCompletion`.
- Add `property int completionLimit: 5`, `property var completions: []`, `property bool completionActive: false`, plus internal `property string completionBaseQuery`, `property int completionIndex`, `property bool internalCompletionUpdate`.
- Add `Timer { id: completionTimer; interval: 40; repeat: false; onTriggered: completionProc.search(root.query) }`, restarted from `onQueryChanged` when `Config.options.search.enableCompletions && root.query.length > 0`; otherwise clear `completions` and call `resetCompletion()`.
- Add `Process { id: completionProc; function search(q) { ... ["python3", root.helperScriptPath, "complete", q] ... } }` with `stdout: SplitParser` calling `root.setCompletions(parsed)` on success and `root.setCompletions([])` on parse failure.
- Add `function setCompletions(data)` defined as `root.completions = (data ?? []).slice(0, root.completionLimit)`.
- In `onQueryChanged`, skip the reset when `internalCompletionUpdate` is true (programmatic accept).
- Add `function acceptCompletion(index = -1) -> string`: obey Task 3 semantics — no completions → return `query` unchanged; negative index → first press snapshots `completionBaseQuery` and uses index 0, later presses cycle `(completionIndex + 1) % completions.length`; non-negative index → snapshot base if inactive and clamp to `[0, completions.length-1]`; compute `next = LauncherCompletion.replaceToken(completionBaseQuery, completions[completionIndex])`; guard with `internalCompletionUpdate` while assigning `root.query = next`, then return `next`.
- Add `function resetCompletion()` clearing active/base/index.
- In `modules/common/Config.qml`, add `property bool enableCompletions: true` inside the `search` JsonObject.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `QUICKSHELL_TEST_FILES=tst_launcher_search.qml bash tests/run-shell-tests.sh`
Expected: PASS with `failed=0` for `tst_launcher_search.qml`.

- [ ] **Step 5: Commit**

```bash
git add modules/common/Config.qml services/LauncherSearch.qml tests/shell-tests/tst_launcher_search.qml
git commit -m "feat(launcher): add shared tab-completion engine"
```

---

### Task 4: ii Overview strip and Tab wiring

**Files:**
- Create: `modules/ii/overview/CompletionStrip.qml`
- Modify: `modules/ii/overview/SearchWidget.qml:211-245` (insert strip; update delegate Tab at line 311)
- Modify: `modules/ii/overview/SearchBar.qml:108-116` (replace Tab handler)

**Interfaces:**
- Consumes: `LauncherSearch.completions`, `LauncherSearch.acceptCompletion(index)` from Task 3.
- Produces: `CompletionStrip` with `property var entries: LauncherSearch.completions`, showing up to 5 chips; each chip's click calls `LauncherSearch.acceptCompletion(index)` directly.

- [ ] **Step 1: Write the failing static wiring test**

Create `tests/test_launcher_completion_wiring.py` with `unittest` tests that read the three files above and assert:
- `test_ii_searchbar_tab_uses_engine`: `SearchBar.qml` contains `Qt.Key_Tab` and `LauncherSearch.acceptCompletion()`.
- `test_ii_delegate_tab_uses_engine`: `SearchWidget.qml` delegate Tab block contains `LauncherSearch.acceptCompletion(` and no assignment of `LauncherSearch.query` from `results[0].name`.
- `test_ii_strip_present`: `SearchWidget.qml` contains `CompletionStrip` and `CompletionStrip.qml` contains `acceptCompletion(`.

- [ ] **Step 2: Run it to verify it fails**

Run: `python3 -m pytest tests/test_launcher_completion_wiring.py -q`
Expected: FAIL on all three assertions.

- [ ] **Step 3: Implement the ii UI**

- `CompletionStrip.qml`: `RowLayout` of at most five `Rectangle` chips with `Text` labels using `Appearance.font.pixelSize.small` and `Appearance.colors.colOnSurfaceVariant`; label is `entry.display`; `MouseArea` click calls `LauncherSearch.acceptCompletion(index)` and refocuses the search input. Use existing `Command`/`File`/`Folder` keys if a type label is needed; add no new `Translation.tr` strings.
- `SearchWidget.qml`: insert the strip in `columnLayout` immediately after `SearchBar` and before the separator `Rectangle`; `visible: root.showResults && LauncherSearch.completions.length > 0`; replace the delegate Tab block so it calls `LauncherSearch.acceptCompletion()`, assigns the returned string to `searchBar.searchInput.text`, moves the cursor to the end, accepts the event, and calls `root.focusSearchInput()`.
- `SearchBar.qml`: replace the Tab handler with a call to `LauncherSearch.acceptCompletion()`, assigning the returned string to `searchInput.text` and `searchInput.cursorPosition`, then `event.accepted = true`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m pytest tests/test_launcher_completion_wiring.py -q`
Expected: PASS for the three ii tests (Waffle tests from Task 5 will be appended there).

- [ ] **Step 5: Commit**

```bash
git add modules/ii/overview/CompletionStrip.qml modules/ii/overview/SearchWidget.qml modules/ii/overview/SearchBar.qml tests/test_launcher_completion_wiring.py
git commit -m "feat(launcher): wire tab completions into ii overview search"
```

---

### Task 5: Waffle start menu strip and Tab wiring

**Files:**
- Create: `modules/waffle/startMenu/CompletionStrip.qml`
- Modify: `modules/waffle/startMenu/SearchBar.qml:20,57-96` (strip below outline; adjust implicitHeight)
- Modify: `modules/waffle/startMenu/StartMenuContent.qml:25-83` (Tab branch)
- Test: `tests/test_launcher_completion_wiring.py` (append two tests)

**Interfaces:**
- Consumes: same `LauncherSearch` API as Task 4.
- Produces: Waffle `CompletionStrip` with the same ≤5 chips calling `LauncherSearch.acceptCompletion(index)`, styled with `Looks.colors` / `Looks.font`.

- [ ] **Step 1: Write the failing tests**

Append to `tests/test_launcher_completion_wiring.py`:
- `test_waffle_tab_uses_engine`: `StartMenuContent.qml` contains `Qt.Key_Tab` and `LauncherSearch.acceptCompletion()`.
- `test_waffle_strip_present`: `SearchBar.qml` contains `CompletionStrip` and `CompletionStrip.qml` contains `LauncherSearch.acceptCompletion(`.

- [ ] **Step 2: Run them to verify they fail**

Run: `python3 -m pytest tests/test_launcher_completion_wiring.py -q`
Expected: FAIL on the two new assertions.

- [ ] **Step 3: Implement the Waffle UI**

- `CompletionStrip.qml`: mirror the ii strip with `Looks.colors` / `Looks.font` instead of `Appearance`; chips call `LauncherSearch.acceptCompletion(index)` on click and refocus via `searchInput.forceActiveFocus()`.
- `SearchBar.qml`: add the strip anchored just below `outline` (`top: outline.bottom; topMargin: 4`) with `visible: LauncherSearch.completions.length > 0`; extend `implicitHeight` by `strip.implicitHeight` when visible so the panel does not clip it.
- `StartMenuContent.qml`: add an early branch in `Keys.onPressed` — `if (event.key === Qt.Key_Tab) { searchBar.text = LauncherSearch.acceptCompletion(); searchBar.searchInput.cursorPosition = searchBar.text.length; event.accepted = true; return; }` — before the printable-character check at line 62. Do not touch the Escape or Backspace branches.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m pytest tests/test_launcher_completion_wiring.py -q`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/waffle/startMenu/CompletionStrip.qml modules/waffle/startMenu/SearchBar.qml modules/waffle/startMenu/StartMenuContent.qml tests/test_launcher_completion_wiring.py
git commit -m "feat(launcher): wire tab completions into waffle start menu"
```

---

### Task 6: Full verification

**Files:** none (verification only).

**Interfaces:** consumes all tasks.

- [ ] **Step 1: Run the Python suite**

Run: `python3 -m pytest tests/test_super_menu_completion.py tests/test_launcher_completion_wiring.py -q`
Expected: PASS (12 tests).

- [ ] **Step 2: Run the qmltestrunner suite**

Run: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input modules/common/functions -functions`
Expected: no failures, including the new `tst_launcher_completion.qml`.

- [ ] **Step 3: Run the hosted shell suite**

Run: `bash tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT` with no new failures. Known pre-existing baseline failures (`tst_bar_content`, `tst_thumbnail_image`) may remain; do not fix them here.

- [ ] **Step 4: Run the QML compile check**

Run: `bash tests/qml-compile-check.sh`
Expected: PASS for all changed QML files.

- [ ] **Step 5: Run the functional coverage check**

Run: `bash tests/functional-coverage.sh`
Expected: no new UNMAPPED entries; `modules/common/functions/LauncherCompletion.js` is covered by its `tst_launcher_completion.qml`.

- [ ] **Step 6: Commit any verification-driven fixes**

```bash
git add -A
git commit -m "test(launcher): verify tab completion gates"
```

Omit this step if no fixes were needed.
