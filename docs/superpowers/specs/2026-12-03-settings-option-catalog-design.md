# Settings option catalog — design

Date: 2026-12-03

## Intent

The in-Settings search should find every option inside grouped/collapsible
`ContentSection` blocks by its visible label **or** its config parameter/path,
and offer the same live inline control the global launcher search offers.
Today both surfaces call `services/SettingsSearchIndex.qml`, which infers
options by parsing each page's QML source line by line: it sees labels only,
never config paths, and the in-Settings pane renders no controls.

Approach chosen: **B — one authoritative catalog**. At runtime, no QML source
is parsed; a committed catalog is the single source of searchable options.

## Goals

- One catalog entry per user-facing option: exact config path, page ID,
  section/subsection, label, icon, control reference.
- Search matches visible label, raw label, section, page, keywords, and the
  dotted/camelCase config path (`cardWidth`, `windowSwitcher.cardWidth`).
- Both the launcher and the in-Settings pane show the same inline control for a
  hit (preserving global search's rule of hiding `select` controls with 5+
  options).
- Selecting a hit deep-links, expands any collapsed block, and flashes the row.
- Dashboard style is in scope: its cards are searchable and deep-linkable too.

## Non-goals / anti-goals

- No runtime QML parsing and no second search engine.
- Do not change page IDs, keybind search, or the launcher's dashboard-style
  behavior of hiding settings hits.
- Do not replace `ConfigOptionCatalog`: `AllSettingsConfig.qml` reset and its
  tests depend on `paths`/`defaults`/`sections`/`hiddenPaths`.

## Constraints

- 43 settings pages, ~558 labelled control blocks, ~414 unique
  `Config.options` paths.
- `ConfigOptionCatalog`: 18 advanced paths. `SettingsQuickControls`: 229
  curated keys (169 two-part `page:label`, 53 three-part, 7 four-part).
  `DashboardSettingsCatalog`: 43 unique `hyprland:opt:*` keys, ~376 card keys.
- 73 labels repeat across pages; entries must be keyed by
  page + section + subsection + label + path, never by label alone.
- `ContentPage.goTo()` matches section/subsection via the exact lowercased raw
  `Translation.tr("…")` literal (`title ?? text`), so the catalog must preserve
  literals byte-for-byte.
- Translation key count is pinned at 2017 (`tst_translation.qml`): the catalog
  may only reuse existing literals, never introduce new ones.
- `test_settings_pages_registry.py` pins the literal page-keyword lines in
  `SettingsSearchIndex.qml`; keep them.
- `functional-coverage.sh` maps every QML file declaring a JS function to a
  `tst_*.qml`; wire or exempt new files.

## Decisions made here

- Dashboard cards map to existing `SettingsPages.qml` IDs through an explicit
  display-name → pageId map. `Hyprland` cards map by option prefix to the six
  split IDs (`hyprland-displays`, `hyprland-layout`, `hyprland-input`,
  `hyprland-decoration`, `hyprland-behaviour`, `hyprland-startup`).
- Controls are resolved from the existing curated inventories
  (`SettingsQuickControls.find`/`controls`, `DashboardSettingsCatalog.controlFor`)
  rather than synthesized for all 414 paths. Global search already has no
  control for most options; matching that behavior is the goal.
- `settings.collapsedSections` deep-link expansion is unchanged for
  classic/unified/categories. Dashboard gets its own target handling.
- Dev-time hot reindexing is intentionally lost; a drift test in CI keeps the
  committed catalog honest.

## Approaches considered

- **A — extend the shared source parser** (rejected): smaller, but cannot index
  config paths reliably and keeps the heuristic parser.
- **B — authoritative catalog** (chosen): precise paths and one shared result
  model; cost is an inventory and a drift test.
- **C — in-page live filter** (rejected): only searches the open page, so it
  cannot match global search.

## Parts

1. `services/SettingsOptionCatalog.qml` — committed catalog singleton. Entry:
   `{path, label, pageId, section, subsection, icon, type, controlKey, keywords}`.
   Consumes `ConfigOptionCatalog`, classic page entries, and dashboard cards.
2. `scripts/generate-settings-option-catalog.py` — dev-only seeder; walks page
   QML plus the three existing inventories; an overrides file records ambiguous
   widgets; writes the catalog file. Never runs at app startup.
3. `services/SettingsSearchIndex.qml` — build the index from the catalog;
   keep `search(query, limit, includeKeybinds)` signature and result shape; add
   path/label haystack terms, an exact-path score bonus, and `control`.
4. `modules/common/widgets/SettingInlineControl.qml` — extract the four control
   components from `SearchItem.qml`; use in both search UIs.
5. Dashboard target handling — accept a settings target, select the card's
   page/card, scroll and highlight.
6. Tests — update `tst_settings_search.qml`, Python wiring tests, add catalog
   integrity/drift tests and dashboard target tests.

## What is left to the implementer

- Exact override entries for ambiguous/compound widgets.
- Final row layout/copy polish in the Settings search pane.
- Test adjustments implied by the interfaces above.
