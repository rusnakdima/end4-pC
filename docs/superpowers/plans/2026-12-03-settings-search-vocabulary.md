# Settings Search Vocabulary Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Settings search index only visible 2–3 level words (page, section, label), drop config-path matching, and render a page → section → option tree.

**Architecture:** The generated catalog stays the metadata source for deep links and inline controls. It gains a lowercase `searchTerms` vocabulary built from label/section/subsection/keywords only; `SettingsSearchIndex.search()` matches that plus translated labels/page names, and `searchTree()` flattens to three levels. Inline controls are built only for hits surviving the limit.

**Tech Stack:** QML/Quickshell singletons, hosted QtTest shell harness, Python 3 generator and unittest.

**Spec:** `docs/superpowers/specs/2026-12-03-settings-search-vocabulary-design.md`

## Global Constraints

- `searchTerms` contains visible words only: label, section, subsection, curated keywords. Never `path`, option values, types or ranges.
- No runtime JSON parsing; the catalog remains generated at build time.
- `SettingsSearchIndex.search()` return shape stays: `{pageId, pageName, icon, kind, section, rawSection, subsection, rawSubsection, label, rawLabel, path, control, score}`.
- Search tree has exactly three levels: page depth 0 → section depth 1 → option/keybind depth 2.
- Launcher limit stays 8; sidebar limit becomes 20.
- Deep links keep using raw label/section/subsection: `GlobalStates.openSettingsAt(pageId, rawLabel, rawSection, rawSubsection)`.
- Keep the existing `navContentHeight()` data-driven freeze fix and the `test_broad_search_does_not_stall_the_sidebar` regression.
- Run `python3 scripts/generate-settings-option-catalog.py --check` after every data-file change.

## Review Focus

- A query equal to a config path (`windowSwitcher.cardWidth`) returns no settings hit instead of the option.
- A non-English locale still matches translated labels/sections even though `searchTerms` is English.
- A child-page hit (`cast`) deep-links with `pageId: "cast"` and the page row shows `Network › Cast`.
- A broad one-letter query keeps the sidebar responsive and never exceeds 20 hits.
- A page-only hit from `summary`/`keywords` (`clock` → Date & time) still produces a selectable page node, and option hits under the same page do not hide it.

---

### Task 1: Visible-word vocabulary and path-free matching

**Files:**
- Modify: `scripts/generate-settings-option-catalog.py`
- Modify: `services/SettingsOptionCatalogData.qml` (regenerated)
- Modify: `services/SettingsSearchIndex.qml:51-124`
- Test: `tests/test_settings_search_paths.py`
- Test: `tests/test_settings_option_catalog.py`
- Test: `tests/shell-tests/tst_settings_search.qml`

**Interfaces:**
- Produces on every generated entry: `searchTerms: string` — lowercase, space-separated, built from `label + section + subsection + keywords` only.
- `SettingsSearchIndex.search(query, limit, includeKeybinds)` keeps its existing signature and result shape.

- [ ] **Step 1: Write the failing Python tests**

In `tests/test_settings_search_paths.py`, replace `test_exact_path_match_outranks_labels` with:

```python
def test_config_paths_are_not_search_vocabulary(self):
    self.assertNotIn("path.toLowerCase() === queryText", self.index)
    self.assertNotIn("score = Math.max(score, 200)", self.index)
    self.assertIn("entry.searchTerms", self.index)


def test_vocabulary_excludes_config_paths(self):
    checked = 0
    for line in self.catalog.splitlines():
        if "pageId:" not in line:
            continue
        path = re.search(r'\bpath:\s*"([^"]*)"', line)
        terms = re.search(r'\bsearchTerms:\s*"([^"]*)"', line)
        self.assertIsNotNone(terms, line)
        value = terms.group(1)
        self.assertEqual(value, value.lower(), line)
        if path and path.group(1):
            self.assertNotIn(path.group(1).lower(), value, line)
            checked += 1
    self.assertGreater(checked, 100)
```

Add `import re` at the top.

In `tests/test_settings_option_catalog.py`, add `searchTerms` to the `entries()` field map and add:

```python
def test_every_entry_has_a_lowercase_vocabulary():
    for row in entries():
        assert row["searchTerms"], row
        assert row["searchTerms"] == row["searchTerms"].lower(), row
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m unittest tests.test_settings_search_paths tests.test_settings_option_catalog -v`
Expected: FAIL — `searchTerms` missing from the catalog and from the index source.

- [ ] **Step 3: Generate `searchTerms` in the catalog**

In `scripts/generate-settings-option-catalog.py`, add:

```python
def search_terms(entry):
    keywords = entry.get("keywords") or []
    if isinstance(keywords, str):
        keywords = keywords.split()
    words = [entry.get("label", ""), entry.get("section", ""), entry.get("subsection", "")]
    words.extend(keywords)
    return " ".join(word for word in words if word).lower()
```

In `qml_entry()`, append `searchTerms: q(search_terms(entry))` after `controlKey` (before `from`/`to`). Regenerate:

Run: `python3 scripts/generate-settings-option-catalog.py`
Expected: `wrote <n> entries to services/SettingsOptionCatalogData.qml` and every line now has `searchTerms`.

- [ ] **Step 4: Match only the vocabulary in `SettingsSearchIndex.search()`**

Replace the entry haystack block in `services/SettingsSearchIndex.qml` with:

```qml
const subsection = Translation.tr(entry.subsection ?? "");
const keywords = (root.pageKeywords[page.id] ?? []).join(" ");
const haystack = (String(entry.searchTerms ?? "") + " " + label + " " + rawLabel
    + " " + section + " " + subsection + " " + pageName + " " + keywords).toLowerCase();
```

Delete the `path` and `path.replace(/\./g, " ")` terms, the `queryText` variable, and the entire path score block (`path.toLowerCase() === queryText`, `endsWith`). Keep `path` in the returned object for navigation/control only.

- [ ] **Step 5: Update the QML search tests**

In `tests/shell-tests/tst_settings_search.qml`:

- Add `searchTerms` to all three `fixtureEntries`, e.g. `searchTerms: "zqalpha zqsection"`.
- Replace `test_exact_config_path_ranks_first`, `test_partial_config_path_finds_option`, and `test_searching_a_config_path_finds_the_option` with:

```qml
function test_config_path_is_metadata_not_search_text() {
    const saved = SettingsSearchIndex.entriesByPage;
    const patched = Object.assign({}, saved);
    patched["about"] = [
        { kind: "option", section: "Zqsection", subsection: "", label: "Zqalpha",
          path: "zq.hidden.path", searchTerms: "zqalpha zqsection", controlKey: "" }
    ];
    SettingsSearchIndex.entriesByPage = patched;
    compare(SettingsSearchIndex.search("zq.hidden.path", 10).length, 0);
    compare(SettingsSearchIndex.search("zqalpha", 10).length, 1);
    SettingsSearchIndex.entriesByPage = saved;
}

function test_visible_words_find_the_option_and_its_control() {
    const results = SettingsSearchIndex.search("card width", 10);
    const hit = results.find(result => result.path === "windowSwitcher.cardWidth");
    verify(hit !== undefined, "visible label words must find the option");
    compare(hit.label, "Card width");
    compare(hit.pageId, "all-settings");
    verify(hit.control !== null, "the result must still carry a live control");
    compare(hit.control.type, "spin");
}

function test_translated_label_words_still_match() {
    const saved = Translation.translations;
    Translation.isLoading = false;
    Translation.translations = Object.assign({}, saved, { "Card width": "Zqtranslated width" });
    const results = SettingsSearchIndex.search("zqtranslated", 10);
    verify(results.some(result => result.path === "windowSwitcher.cardWidth"),
        "translated labels must match even though searchTerms is English");
    Translation.translations = saved;
}
```

Keep `test_catalog_entries_are_indexed_with_paths` but rename it to `test_catalog_entries_keep_paths_for_navigation`; it still asserts paths exist as metadata.

- [ ] **Step 6: Run the focused tests**

Run:
```bash
python3 -m unittest tests.test_settings_search_paths tests.test_settings_option_catalog -v
QUICKSHELL_TEST_FILES="tst_settings_search.qml" tests/run-shell-tests.sh
```
Expected: Python `OK`; shell `SHELL_TEST_RESULT passed=<n> failed=0`.

- [ ] **Step 7: Commit**

```bash
git add scripts/generate-settings-option-catalog.py services/SettingsOptionCatalogData.qml \
  services/SettingsSearchIndex.qml tests/test_settings_search_paths.py \
  tests/test_settings_option_catalog.py tests/shell-tests/tst_settings_search.qml
git commit -m "feat(settings): search visible words instead of config paths"
```

---

### Task 2: Three-level search tree and sidebar limit

**Files:**
- Modify: `services/SettingsSearchIndex.qml:132-238`
- Modify: `modules/ii/settings/SettingsSidebarPane.qml:31-33`
- Test: `tests/shell-tests/tst_settings_search.qml`
- Test: `tests/shell-tests/tst_unified_settings.qml`

**Interfaces:**
- Produces `SettingsSearchIndex.searchTree(query, limit, includeKeybinds) -> [node]` where `node = {nodeId, kind, label, pageId, depth, section, result, children}` and `depth ∈ {0,1,2}`.
- Node ids: `page:<pageId>`, `section:<pageId>:<rawSection>[:<rawSubsection>]`, `option:<pageId>:<rawLabel>`, `keybind:<pageId>:<rawLabel>`.
- Keybind hits have no `rawSection`; use `hit.rawSection ?? hit.section` for the section key and label.
- Page labels: top-level `page.name`; child `parent.name + " › " + page.name`.
- Section labels: `hit.section + (hit.subsection ? " › " + hit.subsection : "")`.

- [ ] **Step 1: Write the failing tree tests**

In `tests/shell-tests/tst_settings_search.qml`, replace `test_search_tree_groups_hits_into_topic_page_section_leaf` with:

```qml
function test_search_tree_groups_hits_into_page_section_leaf() {
    const tree = SettingsSearchIndex.searchTree("codec", 10, false);
    verify(tree.length > 0, "no tree for codec");
    const page = tree.find(node => node.nodeId === "page:cast");
    verify(page !== undefined, "cast must be a top-level page node");
    compare(page.label, "Network › Cast");
    compare(page.depth, 0);
    const section = page.children.find(node => node.kind === "section" && node.section === "Stream");
    verify(section !== undefined, "the Stream section must be present");
    compare(section.depth, 1);
    const codec = section.children.find(node => node.label === "Codec");
    verify(codec !== undefined, "the Codec option must be a leaf");
    compare(codec.depth, 2);
    compare(codec.nodeId, "option:cast:Codec");
    compare(codec.result.pageId, "cast");
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `QUICKSHELL_TEST_FILES="tst_settings_search.qml" tests/run-shell-tests.sh`
Expected: FAIL — `page:cast` / depth assertions do not exist yet.

- [ ] **Step 3: Implement the three-level tree**

In `services/SettingsSearchIndex.qml`, replace the `topicByGroup` / `topicTitles` grouping inside `searchTree()` with:

- A `pagesById` map and `roots = []` keyed by `page:<pageId>`.
- For each hit, resolve `page = pagesById[hit.pageId]` and `parent = page.parentId ? pagesById[page.parentId] : null`.
- Find/create the page node with `label: parent ? parent.name + " › " + page.name : page.name`, `depth: 0`, `pageId: page.id`.
- If `hit.kind === "page"`, set `pageNode.result = hit` and continue.
- Find/create the section node inside the page with `nodeId: "section:" + hit.pageId + ":" + rawSection + (rawSubsection ? ":" + rawSubsection : "")`, `label: hit.section + (hit.subsection ? " › " + hit.subsection : "")`, `depth: 1`, `section: rawSection`.
- Push the leaf with `nodeId: hit.kind + ":" + hit.pageId + ":" + (hit.rawLabel ?? hit.label)`, `depth: 2`, `result: hit`.
- Keep the extra page hits from `page.summary` / `page.keywords` / `page.category`; attach them to the same page node as `result`.
- Return `roots`; do not create topic or child-page nodes.

In `modules/ii/settings/SettingsSidebarPane.qml`, change the search call from `SettingsSearchIndex.searchTree(root.searchQuery, 40, true)` to `SettingsSearchIndex.searchTree(root.searchQuery, 20, true)`.

- [ ] **Step 4: Update the sidebar tree tests**

In `tests/shell-tests/tst_unified_settings.qml`:

- In `test_search_tree_expands_collapses_and_keyboard_scroll`, replace `topic:connectivity` with `page:cast` and expect exactly that one row after collapsing.
- In `test_search_tree_visual_rows_are_indented_and_have_no_cards`, replace `topic:connectivity` / `child:cast` / `option:cast:Codec` lookups with `page:cast` / `section:cast:Stream` / `option:cast:Codec`, and assert `marginOf(page) < marginOf(section) < marginOf(option)`.
- Keep `test_broad_search_does_not_stall_the_sidebar`; its `flatTreeRows.length > 10` still holds for 20 hits.

- [ ] **Step 5: Run the focused shell tests**

Run:
```bash
QUICKSHELL_TEST_FILES="tst_settings_search.qml,tst_unified_settings.qml" tests/run-shell-tests.sh
```
Expected: `SHELL_TEST_RESULT passed=<n> failed=0` (the pre-existing `tst_unified_settings` content-pane geometry assertion may still fail; it failed before this work and is unrelated — record it).

- [ ] **Step 6: Commit**

```bash
git add services/SettingsSearchIndex.qml modules/ii/settings/SettingsSidebarPane.qml \
  tests/shell-tests/tst_settings_search.qml tests/shell-tests/tst_unified_settings.qml
git commit -m "feat(settings): flatten search results to three levels"
```

---

### Task 3: Lazy controls, docs, and full verification

**Files:**
- Modify: `services/SettingsSearchIndex.qml:122-124`
- Modify: `services/SettingsOptionCatalog.qml:15-67`
- Modify: `docs/settings-search-catalog.md`
- Modify: `docs/superpowers/specs/2026-12-03-settings-sidebar-option-search-design.md`
- Test: `tests/shell-tests/tst_settings_search.qml`

**Interfaces:**
- `SettingsOptionCatalog.controlBuildCount: int` — test-only diagnostic counter incremented by `controlFor()`.
- `search()` attaches `control` only to the results returned by `slice(0, limit)`.
- No `entry` field may leak into a returned result.

- [ ] **Step 1: Add the failing control-build test**

In `tests/shell-tests/tst_settings_search.qml`, add:

```qml
function test_controls_are_built_only_for_limited_hits() {
    SettingsOptionCatalog.controlBuildCount = 0;
    const results = SettingsSearchIndex.search("a", 2);
    verify(results.length > 0);
    verify(SettingsOptionCatalog.controlBuildCount <= 2,
        "built " + SettingsOptionCatalog.controlBuildCount + " controls for "
        + results.length + " limited hits");
    for (const result of results)
        verify(!("entry" in result), "internal catalog entry leaked into a result");
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `QUICKSHELL_TEST_FILES="tst_settings_search.qml" tests/run-shell-tests.sh`
Expected: FAIL — `controlBuildCount` is undefined, or more than 2 controls are built before the limit.

- [ ] **Step 3: Add the counter and build controls only after the limit**

In `services/SettingsOptionCatalog.qml`, add `property int controlBuildCount: 0` near `id: root`, and increment it at the top of `controlFor()` (`root.controlBuildCount++`).

In `SettingsSearchIndex.search()`, keep the matching `entry` on each internal result, then replace the final lines with:

```qml
results.sort((a, b) => b.score - a.score);
const limited = results.slice(0, limit);
for (const result of limited) {
    const entry = result.entry;
    delete result.entry;
    result.control = entry ? SettingsOptionCatalog.controlFor(entry) : null;
}
return limited;
```

Page and keybind results have no `entry`; they get `control: null`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `QUICKSHELL_TEST_FILES="tst_settings_search.qml" tests/run-shell-tests.sh`
Expected: PASS with `SHELL_TEST_RESULT passed=<n> failed=0`.

- [ ] **Step 5: Update the docs**

In `docs/settings-search-catalog.md`, replace the ranking description with: search matches label, section/subsection, page name and keywords; `path` is navigation/control metadata and is never searched; the tree is page → section → option. In `docs/superpowers/specs/2026-12-03-settings-sidebar-option-search-design.md`, add one line at the top of the tree section: "Superseded 2026-12-03: searchTree is now page → section → option; see `2026-12-03-settings-search-vocabulary-design.md`."

- [ ] **Step 6: Run the full focused verification**

```bash
python3 scripts/generate-settings-option-catalog.py --check
python3 -m unittest tests.test_settings_search_paths tests.test_settings_option_catalog -v
python3 -m unittest tests.test_settings_audit_fixes -v
QUICKSHELL_TEST_FILES="tst_settings_search.qml,tst_unified_settings.qml,tst_launcher_search.qml,tst_settings_option_catalog.qml" tests/run-shell-tests.sh
tests/qml-compile-check.sh services/SettingsSearchIndex.qml modules/ii/settings/SettingsSidebarPane.qml
```

Expected: generator check exits 0; Python `OK`; shell `SHELL_TEST_RESULT passed=<n> failed=0` except the documented pre-existing `tst_unified_settings` geometry failure; qml-compile-check reports the same pre-existing import diagnostics as before this change (compact new ones). Record the exact counts.

- [ ] **Step 7: Commit**

```bash
git add services/SettingsSearchIndex.qml services/SettingsOptionCatalog.qml \
  tests/shell-tests/tst_settings_search.qml \
  docs/settings-search-catalog.md \
  docs/superpowers/specs/2026-12-03-settings-sidebar-option-search-design.md \
  docs/superpowers/specs/2026-12-03-settings-search-vocabulary-design.md
git commit -m "perf(settings): build search controls only for limited hits"
```

---

## Self-Review

- **Spec coverage:** vocabulary (Task 1), path-free matching (Task 1), 3-level tree (Task 2), sidebar 20 cap (Task 2), lazy controls (Task 3), docs/verification (Task 3). Every goal in the design has a task.
- **Step scan:** each test/code/verification step names the exact file, function and expected result; no "handle edge cases" placeholders.
- **Type consistency:** `searchTerms` is a string on every entry; `searchTree` nodes use `nodeId/kind/label/pageId/depth/section/result/children`; `search()` result keys match the existing contract.
- **Review Focus:** path-only queries (Task 1 test), translated labels (Task 1 haystack), child-page deep link (Task 2 test), broad-query responsiveness (existing regression + Task 2 cap), page metadata hits (existing `clock` test).
- **Proportion:** three tasks, one generator change, two QML changes, focused tests; no code transcripts beyond the signatures and assertions needed to make each step unambiguous.
