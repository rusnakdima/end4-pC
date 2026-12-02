# Launcher global search tabs — design

Date: 2026-12-02

## Intent

Typing in the global search (ii Overview) currently returns one flat, 15-item
list in which browser-history suggestions, recent web searches and direct-domain
results are enabled by default. Apps are appended late in `computeAllResults()`,
so a search for an app is routinely buried under website links. The user wants
search **content separated into tabs** inside the global search widget, with
Windows 11-style `<type>:` operators (`apps:`, `media:`, …) that jump straight to
a tab, and with the set of searched sources manageable in Settings.

The "Media" tab means the user's real local media files — pictures, videos and
music in their user folders — not just Spotify or a now-playing track.

## Goals

- Six tabs in the ii Overview global search, in this order: **All, Apps, Links,
  Commands, Folders, Media**, rendered as a segmented strip directly under the
  search input (option A from the mockup).
- **All is clean by default:** it contains apps, commands, folders and media, but
  never links, unless the user enables "Include links in All" in Settings. Each
  category gets a small cap in All so no source can push apps off the list.
- Results are categorized at creation time in `LauncherSearch`; one
  `activeCategory` property drives filtering. The tab strip is a thin view.
- Typing `apps:`, `links:`/`web:`, `cmd:`/`commands:`, `folders:`/`files:`,
  `media:` or `settings:` switches to that tab and is consumed from the input.
- Settings exposes: which categories are enabled, the default tab, "include
  links in All", the existing omni switches, and the media folder list.
- Media results come from local files found on demand with `fd` (no background
  index), opened with the system default application.

## Non-goals

- No changes to the Waffle start menu. It keeps using `LauncherSearch.results`
  and its existing category strip and behaviour, unchanged. Word-prefix parsing
  is disabled there.
- No new persistent media index, database or thumbnail generation.
- No change to existing symbol prefixes (`>`, `$`, `/`, `?`, `=`, `;`, `:`, `.`,
  `<`), Tab completion, Enter/arrow selection, or result execution semantics.
- No change to `resultsLimit` (15) or to the ordering of `computeAllResults()`.
- No new runtime dependencies; Python 3 standard library and existing `fd` only.

## Anti-goals

- Website links reappearing in the default All tab.
- Apps being pushed below the visible slice by media or command results.
- Breaking the Waffle start menu or the existing 15-result cap.

## Constraints

- `LauncherSearch.qml` is in `tests/coverage-exemptions.txt`; new Python helper
  code and new pure logic need their own tests.
- `tests/shell-tests/tst_translation.qml` pins the English key count (currently
  **1965**, while `translations/en_US.json` actually has **2001** — the pin is
  already stale). Adding "Links", "Folders", "Video" and any Settings labels
  must update `translations/en_US.json` (and the other locale files at least as
  fallbacks) and re-check the pin against the hosted suite. Do not report the
  stale-pin discrepancy as a new failure caused by this work.
- Both panel families must keep loading: `Config.options.panelFamily` defaults
  to `"ii"`; `"waffle"` still works.
- The repo has unrelated uncommitted changes (`install.sh`, `install-system.sh`
  and `scripts/tui/`); do not touch them.

## Approaches considered

1. **Categorization in `LauncherSearch` (chosen).** Tag each result factory with
   a stable category ID; add `activeCategory` and a filtered `tabResults` list;
   parse word prefixes in the engine; the widget only draws the tab strip and
   sets the category. One source of truth, one cap, one execution path. Cost:
   careful edits to the large `computeAllResults()` and its tests.
2. **Filter in the widget only.** Leave the engine untouched and filter
   `LauncherSearch.results` in `SearchWidget` by `type`. Smaller engine diff,
   but categorization lives in the view, depends on translated `type` strings,
   and cannot recover results already discarded by the 15-item cap.
3. **A dedicated source per tab.** Separate helper/engine calls for each tab.
   Cleanest isolation, most new code, two pipelines to keep in sync.

Approach 1 was chosen by the user.

## Decisions

### Data model and filtering

- `LauncherSearchResult.qml` already has `property string category: type`.
  Every result factory in `computeAllResults()` is tagged with a **stable**
  category ID by setting `factory.category` on the factory function (the same
  technique the clipboard path already uses for `factory.pinned`). IDs: `apps`,
  `links`, `commands`, `folders`, `media`.
- Category mapping:
  - `apps` — DesktopEntry results (`type: "App"`).
  - `links` — browser-history URLs, recent web searches, direct-domain results,
    and the web-search fallback.
  - `commands` — shell commands, launcher actions, Settings results, keybinds,
    math, emoji, symbols, clipboard and AI shortcuts.
  - `folders` — file and folder paths from the existing `/` file search only.
  - `media` — local image/video/audio results from the new `media-search`
    helper, and Spotify results when that opt-in is enabled. Local media always
    keeps the `media` category, even when it lives under a folder in Pictures.
- `computeAllResults(options)` gains an optional argument:
  `{ category: string, perCategory: object, includeMedia: bool }`. With no
  argument it behaves exactly as today. `buildResults()` (which feeds Waffle)
  keeps calling it unfiltered; the new `buildTabResults()` passes
  `activeCategory`, the per-category caps and `includeMedia: true`.
- `property list<var> results` remains the unfiltered list (15 max) so Waffle
  is untouched. `property list<var> tabResults` is the filtered list used by
  the ii global search (15 max). Local media is injected **only** on the
  `buildTabResults()` path, never into `results`.
- `property string activeCategory: "all"` plus
  `function setActiveCategory(category: string)` (validates against the six
  IDs and `Config.options.search.tabs.enabledCategories`).
- Caps in All are maximums applied in a fixed priority order — **apps 6 →
  commands 3 → folders 3 → media 3 → links 2** — stopping as soon as the global
  limit of 15 is reached. Slots are **not** redistributed; the lowest-priority
  categories are simply dropped first. Links are included only when
  `linksInAll` is true. In a dedicated tab: up to 15 results of that category.
  The existing walk/order of `computeAllResults()` is preserved; caps are
  applied when collecting, not by reordering sources.
- Early-return special-prefix branches (clipboard `;`, emoji `:`, keybinds `<`,
  symbols `.`, AI shortcuts, Spotify `p`/`q`) return objects or factories
  before general assembly. They get stable IDs on their objects/factories —
  `commands` for clipboard/emoji/keybinds/symbols/AI, `media` for Spotify — and
  are shown only when the active tab is All or their own category. Per-category
  caps apply to general assembly only; these explicit-prefix branches stay
  exempt so their current behaviour is unchanged. `buildTabResults()` accepts
  both factories and already-created objects.
- `enabledCategories` suppresses its categories everywhere in the global
  search: hidden tabs, no results in All, and prefixes for disabled categories
  are ignored. If `defaultCategory` is later disabled, the effective default
  falls back to `all`.
- The result-stats counters continue to count a recompute per new query, not
  per tab switch; switching tabs must not spawn helper processes unnecessarily.

### Prefix operators

- Prefix parsing is **gated to the ii global search** by
  `property bool tabbedSearchActive` (set true by `SearchWidget.qml` when the
  overview is open, false when it closes). Waffle never sets it, so its input
  and results are untouched.
- In `onQueryChanged`, before any other prefix handling and only when
  `tabbedSearchActive` is true, match
  `^\s*(apps|links|web|cmd|command|commands|folders|files|media|settings):\s*`
  against `root.query`.
- On match, if the category is enabled, set `activeCategory` and rewrite
  `root.query` to the remainder, guarded by an `internalPrefixUpdate` flag so
  the rewrite does not re-trigger parsing. Emit `prefixConsumed(string text)`
  with the remainder.
- The rewrite does **not** reach the text field through the `Synchronizer`: it
  only syncs `searchingText` properties, and `SearchBar.qml:96` only pushes
  text outward. `SearchBar.qml` therefore gets a `Connections` block on
  `LauncherSearch.prefixConsumed` that assigns the remainder to
  `searchInput.text` (with the cursor moved to the end). `onTextChanged` writes
  the same value back to `LauncherSearch.query`, which is a no-op.
- Aliases: `web:` → links, `commands:`/`command:` → commands, `files:` →
  folders, `settings:` → commands (Settings results already live there).
- A prefix for a disabled category, or when `tabbedSearchActive` is false, is
  not consumed and does not switch tabs.
- The tab choice lasts while the global search is open; closing it resets
  `activeCategory` to the effective default.

### Media source

- New `media-search <query> <folders-json> <limit>` subcommand in
  `scripts/super_menu_helper.py`. Folders are passed from QML as a JSON array;
  an empty list means the XDG user directories (Pictures, Videos, Music, with
  Downloads as fallback), read from `~/.config/user-dirs.dirs` where available.
- Use `fd --type f --extension … --max-depth 4 --max-results <limit> -i <query>
  <folders…>` with a 1.5 s timeout; fall back to a depth-capped `os.walk` when
  `fd` is unavailable. Extension sets: images (`png jpg jpeg gif webp bmp svg
  tif tiff ico heic`), video (`mp4 mkv webm avi mov m4v 3gp ogv`), audio
  (`mp3 flac ogg opus wav aac m4a wma`).
- Return the same shape as `make_file_entry()` plus a `kind` field
  (`image`/`video`/`audio`) used for `type` and icon.
- Media opens with the default application via
  `Quickshell.execDetached(["xdg-open", path])`. The existing `file-open`
  helper is **not** reused: it reveals a file in a file manager
  (`dolphin --select` / `nautilus --select`) rather than opening it.
- A 40 ms debounced `Process` in `LauncherSearch` populates
  `mediaSearchResults`, triggered only when the query is non-empty, the tabbed
  search is active, and the active tab is Media or All with media enabled.
  Stale responses are discarded by tracking the query, mirroring
  `fileSearchProc`.

### Settings

- Extend `modules/common/Config.qml` under `search`:
  - `JsonObject tabs` with `string defaultCategory: "all"`,
    `list<string> enabledCategories: ["apps","links","commands","folders","media"]`,
    `bool linksInAll: false`, and
    `JsonObject media { list<string> folders: [] }`.
- Add a "Search content" section to
  `modules/ii/settings/pages/SpotlightConfig.qml` using the existing
  `ConfigSwitch`, `ConfigTextArea` and `ContentSection` widgets:
  switches for the five categories, "Include links in All", the existing
  `omni` switches (browser history, direct URL, file search, Spotify), a
  default-tab selector, and a comma-separated media-folders field.
- No new config mechanism: `JsonObject` persists through the existing config
  file.

### UI

- New `modules/ii/overview/CategoryTabs.qml`: a `RowLayout` of pill buttons for
  the enabled categories, reusing the surface's `Appearance` tokens. Selected
  tab uses the primary color. Clicking calls
  `LauncherSearch.setActiveCategory(id)` and refocuses the input.
- Insert it in `SearchWidget.qml` between `SearchBar` and `CompletionStrip`,
  visible whenever the overview is open. Disabled categories are omitted.
  `SearchWidget` sets `tabbedSearchActive` on open/close.
- `SearchWidget` binds its results view to `LauncherSearch.tabResults` instead
  of `LauncherSearch.results`; selection reset on query/model change stays as
  it is. Enter, Tab and arrow handling are unchanged.
- No tab strip in Waffle.

### Translation strings

Reuse existing keys where possible (`All`, `Apps`, `Commands`, `Media`,
`Settings`, `Image`, `Audio`, `Web`). New keys are expected for `Links`,
`Folders`, `Video` and the Settings labels ("Search content", "Default tab",
"Include links in All", "Media folders", category names where missing).
Add them to every locale file in `translations/` (English value as fallback)
and update the count in `tests/shell-tests/tst_translation.qml` to the actual
post-change count.

## Tests

- `tests/shell-tests/tst_launcher_search.qml`: prefix parsing and consumption,
  gating by `tabbedSearchActive`, category filtering, per-category caps in All,
  dedicated-tab cap, disabled category ignored, `results` unchanged for Waffle.
- `tests/test_super_menu_media_search.py`: extension classification, fd/fallback
  path, limit, dedupe, empty query, folders argument.
- `tests/test_launcher_tabs_wiring.py`: static wiring for `CategoryTabs` in
  `SearchWidget.qml`, the `tabResults` binding, `prefixConsumed` write-back in
  `SearchBar.qml`, and no new Tab-key handling.
- Existing gates: `tests/run-shell-tests.sh`, `tests/qml-compile-check.sh`,
  `tests/functional-coverage.sh`, and the Python suite.

## Left to the builder

- Exact chip sizing, padding, colors and hover/selected states within the
  existing `Appearance` language.
- The precise `fd` invocation flags and the fallback walk's depth guard.
- Empty-state wording for a tab with no results.
- Whether to add keyboard shortcuts for tabs (recommended: none; Left/Right
  stay with result navigation and Tab stays completion).
- Final translation key list and resulting pin count, verified by running the
  hosted suite.
