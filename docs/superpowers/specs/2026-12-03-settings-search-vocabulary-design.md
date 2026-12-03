# Settings search vocabulary + 3-level tree — design

Date: 2026-12-03

## Intent (user's words)

> "indexing options from settings big and me frozen. let's make just reduce deep search but in launcher before implementation this deep searcher he worked fast ... make not deep, just make on 2-3 levels, and use vocabulary that easy search instead of indexing each settings json configs with values and parse because this long"

Approach **A** approved: keep the catalog as metadata, but search a lightweight
visible-word vocabulary and render the result tree in 3 levels.

## What exists today (verified)

- `services/SettingsSearchIndex.qml` matches each catalog entry against
  `label + raw label + section + page name + keywords + config path + dotted path`
  and gives an exact config-path query a score of 200. This is the "deep" part.
- `searchTree()` renders up to 6 levels: topic → page → child page → section →
  subsection → option.
- The sidebar requests 40 hits and auto-expands every node; a one-letter query
  produced 82 rows in the test harness.
- `controlFor()` is evaluated for every matching entry before the result limit.
- The catalog is generated at build time (521 entries, 105 KB); no JSON values
  are parsed at runtime. The generated entries carry `path`, `type`,
  `controlKey`, `from`, `to`, `options` so a hit can deep-link and show a live
  inline control.
- The multi-second freeze measured earlier came from the sidebar's
  `contentHeight` delegate walk, not from the index itself. That is already
  fixed and stays fixed.

## Goals

- Search only words a user can see in Settings: page, section/subsection,
  option/keybind label, and curated keywords.
- Remove config paths and config values from matching and ranking.
- Render search results as page → section → option (3 levels max).
- Keep deep links and the launcher's inline switch/spin/select/slider controls.
- Cut sidebar rows and per-query work without changing the launcher's visual
  result cards.

## Non-goals

- Removing the generated catalog or the generator. It remains the source of
  page/section/label/control metadata.
- Re-parsing settings page QML at runtime.
- Changing non-settings launcher behaviour (apps, files, clipboard, Spotify).
- Searching raw JSON keys/values is deliberately dropped.

## Approaches

1. **A — chosen: visible-word vocabulary + 3-level tree.** Keep catalog
   metadata, add a generated lowercase `searchTerms` field built only from
   visible words, drop `path` from matching/scoring, flatten the tree to
   page → section → option, cap sidebar hits at 20, build inline controls only
   after limiting.
2. **B — minimal path removal.** Drop only `path` from the haystack and the
   exact-path score. Smallest patch, but the tree stays 6 levels and the
   results remain heavier than requested.
3. **C — separate compact vocabulary file.** Generate a page/section word list
   and look up catalog entries only after a hit. Smallest runtime index, but
   adds another generated artifact and lookup layer for little gain over A.

## Design (A)

### Vocabulary

`scripts/generate-settings-option-catalog.py` adds a lowercase `searchTerms`
string to every entry:

```
label + section + subsection + curated keywords
```

No `path`, no option values, no JSON. `SettingsSearchIndex.search()` matches
against `searchTerms + translated label + translated section + page name + page
keywords`. This keeps search working in non-English locales without indexing
config keys. `scoreText()` continues to rank exact label/prefix/word matches;
the path-based 200/15 bonuses are removed.

### Tree

`searchTree()` groups hits as:

```
page (depth 0) → section (depth 1) → option / keybind (depth 2)
```

- A child page (`wifi`, `bluetooth`, `vnc`, `cast`, …) is its own page node
  labelled `Parent › Child` so hierarchy survives without extra levels.
- A subsection is folded into the section label (`Section › Subsection`).
- Page-only hits attach their result to the page node.
- Keybind hits use page `Keyboard` → section `Keybinds` → leaf.
- Extra page hits from `summary` / `keywords` remain page nodes.

### Limits and controls

- Sidebar: `searchTree(query, 20, true)` (down from 40).
- Launcher: `search(query, 8)` unchanged.
- `controlFor()` runs only for hits surviving `slice(0, limit)`; discarded
  matches never create control closures.
- Auto-expand all nodes remains (3 levels × 20 hits is small); the existing
  data-driven `navContentHeight()` prevents layout feedback.

### Compatibility

`search()` keeps returning `pageId`, `pageName`, `icon`, `kind`, `section`,
`rawSection`, `subsection`, `rawSubsection`, `label`, `rawLabel`, `path`,
`control`, `score`; only matching/ranking and tree grouping change. Deep links
via `GlobalStates.openSettingsAt(pageId, rawLabel, rawSection, rawSubsection)`
stay byte-identical.

## Tests

- Unit: config-path-only queries no longer match; label/section/page/keyword
  queries still do; path exact-score test replaced with label ranking.
- Tree: `searchTree("codec")` is page → section → option with depths 0/1/2;
  leaves still map 1:1 to `search()` hits; page hits stay page nodes.
- Sidebar: update node IDs/indentation/expand tests to the 3-level IDs; keep
  the broad-query no-stall regression test.
- Catalog: regeneration test includes `searchTerms`; `--check` stays
  byte-stable.
- Full focused suite: `tst_settings_search`, `tst_unified_settings`,
  `tst_launcher_search`, `tst_settings_option_catalog`, plus the Python
  settings tests.

## Builder calls

- Fold subsection into the section label instead of dropping it.
- Child page label uses `Parent › Child`.
- Sidebar cap 20; launcher cap stays 8.
- Keep inline controls; build them lazily after the limit.
- `searchTerms` is English/generated; translated labels are added at runtime.
