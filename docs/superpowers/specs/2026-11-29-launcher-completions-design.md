# Launcher tab-completion — short design

Date: 2026-11-29

## Intent

The shell's global search should feel like a terminal when typing a command or a
path: a few matching commands/paths appear, and Tab drops the chosen one into
the input so the user can keep typing or press Enter to run it. Today the only
Tab behavior (`modules/ii/overview/SearchBar.qml:108`) replaces the whole query
with `LauncherSearch.results[0].name` (an app or action name), and there is no
command or path completion.

## Goals

- Up to **5** suggestions from two sources: executable commands on `$PATH` and
  filesystem paths.
- Typing `nvi` suggests `nvim`; typing `~/Do` suggests `~/Documents/`.
- Hybrid Tab rule (chosen by the user): whole query when it is a single word;
  the last whitespace-delimited token once a space appears.
- Works in **both** launcher surfaces: the ii Overview global search (default
  panel family) and the Waffle start menu.
- One shared engine and one shared Tab behavior, with thin per-surface visuals.

## Non-goals

- No change to how results are computed, capped (`resultsLimit: 15`), rendered,
  or executed. No change to `$` (shell command) or `/` (file open) semantics.
- No command-history ranking, no shell-specific completion scripts
  (fish/zsh/bash), no command argument completion beyond path/command names.
- No new translatable strings (see Constraints).

## Constraints

- `services/LauncherSearch.qml` is already listed in
  `tests/coverage-exemptions.txt`; a new JS helper under
  `modules/common/functions/` needs its own `tst_*.qml`.
- `tests/shell-tests/tst_translation.qml:71-72` pins the `en_US` key count to
  **1874**. Reuse existing keys (`Command`, `File`, `Folder`) and do not add
  `Translation.tr` calls; the count must stay 1874.
- Both panel families must keep working: `Config.options.panelFamily` defaults
  to `"ii"`, but `"waffle"` is supported.
- Python 3 standard library only; no new dependencies.

## Approaches considered

1. **Shared data + shared logic, thin per-surface strip (picked).**
   `LauncherSearch` owns `completions` (≤5) and `acceptCompletion()`. A new
   `complete` subcommand in `super_menu_helper.py` supplies the data; a pure
   JS module supplies token replacement. Each surface renders its own small
   strip with native styling. Trade-off: two tiny UI edits, no styling hacks.
2. Inject a `Completions` category into `LauncherSearch.results`. Less UI work,
   but completions compete with app/settings results under the 15-result cap.
3. One shared styled strip with theme branches. DRYest visuals, but ii and
   Waffle use different widget/color systems, so theming costs more than two
   small strips.

Approach 1 was chosen.

## Decisions

- **Engine** lives in `services/LauncherSearch.qml`: a 40 ms debounced
  `Process` calling `python3 <helper> complete <query>`, parsed into
  `LauncherSearch.completions`. Each entry is
  `{ text, display, kind: "command"|"path", start, end, prefix }`.
- **Token rule (hybrid):** take the last whitespace-delimited token of the
  query; if the query has no whitespace, the token is the whole query. The
  helper returns `start`/`end` offsets into the original query.
- **Prefix rule:** a leading `$` (shell-command prefix) is excluded from
  command matching and reinserted on replacement. A leading `/`, `~/`, `./`
  (or any token containing `/`) is a path request and is kept as-is.
- **Ranking:** commands (alphabetical, prefix matches first), then paths;
  combined and truncated to 5. Directory suggestions end with `/`.
- **Tab behavior:** first Tab accepts suggestion 0; further Tabs cycle through
  the remaining suggestions by replacing text from the *original* base query.
  Any user edit resets the cycle. Clicking a strip chip accepts that index.
  `LauncherSearch.acceptCompletion(index = -1) -> string` returns the new
  query; `LauncherCompletion.replaceToken(query, completion) -> string` is the
  pure replacement function.
- **UI:** ii — strip inserted between `SearchBar` and the results separator in
  `SearchWidget.qml`; Waffle — strip anchored below the search outline in
  `SearchBar.qml`. Both Tab handlers call `acceptCompletion()`.
- **Config:** `Config.options.search.enableCompletions: bool = true` for
  opt-out. No new config UI is required.

## Left to the builder

- Exact chip styling (radius/padding/color tokens) within each surface's
  existing visual language.
- PATH scan caching strategy in the helper (module-level cache keyed by the
  `PATH` string is sufficient).
- Defensive JSON parsing: malformed/empty helper output clears completions.
