# Fish Ctrl+R Material You History Block Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Ctrl+R in fish/kitty open fzf's history browser themed from end4-pC's live Material 3 palette, with the same treatment on Ctrl+T and Alt+C, shipped by the end4-pC installer.

**Architecture:** A small Python generator maps the existing `colors.json` Material tokens into a one-line fzf options file. A fish `conf.d` snippet sources fzf's native fish integration, overrides the three widgets with thin wrappers that reload that options file on invocation, and falls back to native fish history when fzf is missing. The installer adds `fzf` to the managed packages and generates the theme once at deploy time.

**Tech Stack:** fish 4.x (`conf.d`, key bindings), fzf with `fzf --fish` integration, Python 3 (standard library only), bash installer scripts, pytest.

**Spec:** `docs/superpowers/specs/2026-12-09-fish-history-material-you-design.md` (write this short design doc first if absent, from the approved design: Material You palette, full fzf integration, no custom TUI, graceful fallback).

## Global Constraints

- Palette source: `${XDG_STATE_HOME:-~/.local/state}/quickshell/user/generated/colors.json` — do not add a second palette source.
- Generated options file: `${XDG_STATE_HOME:-~/.local/state}/quickshell/user/generated/fzf-theme.opts`, one line, atomic write, previous file kept when the palette is missing or unparsable.
- No hardcoded hex colours in shipped fish config except one static dark Material fallback string for the first run before any palette exists.
- Never include `--preview` in generated options: fzf's history widget adds its own preview only when none is present.
- Do not change Hyprland keybinds or vi-mode bindings; do not remove fish's native history when fzf is absent.
- `install.sh` must keep its existing flag parsing and exit-code contract (invalid option → status 2, nothing changed).

## Review Focus

1. Palette file missing/corrupt — last good `fzf-theme.opts` stays in place and the fish wrapper still sources a usable theme; test in Task 1.
2. Wallpaper changes while a fish session is open — the next Ctrl+R sees the new colours; test the mtime refresh in Task 2.
3. fzf not installed — no `fzf --fish` sourcing, native Ctrl+R untouched, no errors on shell startup; test in Task 2.
4. fzf clears `FZF_DEFAULT_OPTS_FILE` inside its widgets — theming must travel through `FZF_CTRL_R_OPTS` / `FZF_CTRL_T_OPTS` / `FZF_ALT_C_OPTS`, not that file; test in Task 2.
5. Adding a `--preview` flag would silently kill fzf's built-in history preview — assert generated options contain no `--preview` in Tasks 1 and 2.

---

### Task 1: Palette-to-fzf options generator

**Files:**
- Create: `scripts/colors/fzf-theme.py`
- Test: `tests/test_fish_history_theme.py`

**Interfaces:**
- Consumes: Material 3 token dict from `colors.json` (same tokens `scripts/colors/omp-theme.py` reads: `surface`, `on_surface`, `primary_container`, `on_primary_container`, `primary`, `outline_variant`, `on_surface_variant`, `surface_container_low`, `secondary`).
- Produces: `build_options(tokens: dict[str, str]) -> str` (one line of fzf options), `write_options(options: str, path: str) -> bool` (atomic), `main(argv: list[str]) -> int`; CLI `fzf-theme.py [OUTPUT] [PALETTE]` with the defaults from Global Constraints.

- [ ] **Step 1: Write failing tests for token mapping and safe writes**

In `tests/test_fish_history_theme.py`, add tests that assert: `build_options` with a sample palette contains `bg:#1b1b1f`, `fg:#e3e1e5`, `bg+:#31303e`, `hl:#c9c2ff`, `border:#77737e`, `preview-bg:#26252d`, `--border rounded`, `--height 55%`, `--layout reverse`, `--padding 1,2`, and **does not** contain `--preview`; `write_options` on a corrupt/missing palette returns False and leaves an existing file byte-identical; `main([out, palette])` returns 0 and writes a one-line file.

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m pytest tests/test_fish_history_theme.py -v`
Expected: FAIL — module `scripts.colors.fzf-theme` cannot be imported.

- [ ] **Step 3: Implement `scripts/colors/fzf-theme.py`**

Mirror `scripts/colors/omp-theme.py`: `normalize()` for `#rrggbb`, a role map with fallbacks, `json.load` guarded by `(OSError, ValueError)`, `tempfile.mkstemp` + `os.replace` for atomic output, `chmod 644`, exit 0 on a bad palette without writing. Map roles exactly: `bg`←surface, `fg`/`list-fg`←on_surface, `bg+`←primary_container, `fg+`←on_primary_container, `hl`/`hl+`/`pointer`/`prompt`/`spinner`/`query`←primary, `border`/`preview-border`/`separator`/`scrollbar`←outline_variant, `preview-bg`/`header-bg`←surface_container_low, `header`/`info`←on_surface_variant, `marker`←secondary. Append layout flags from the test.

- [ ] **Step 4: Run tests to verify they pass**

Run: `python3 -m pytest tests/test_fish_history_theme.py -v`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/colors/fzf-theme.py tests/test_fish_history_theme.py
git commit -m "feat: generate Material You fzf options from the end4-pC palette"
```

### Task 2: Fish integration with native fzf widgets

**Files:**
- Create: `dots/.config/fish/conf.d/fzf-history.fish`
- Test: `tests/test_fish_history_theme.py` (extend)

**Interfaces:**
- Consumes: `fzf-theme.opts` path and `colors.json` path from Task 1; generator at `$HOME/.config/quickshell/end4-pC/scripts/colors/fzf-theme.py`.
- Produces: a `__end4pc_fzf_refresh` function; wrappers `__end4pc_fzf_history`, `__end4pc_fzf_file`, `__end4pc_fzf_cd` that refresh options then call `fzf-history-widget`, `fzf-file-widget`, `fzf-cd-widget`; bindings `\cr`, `\ct`, `\ec` in default and insert modes.

- [ ] **Step 1: Write failing tests for the conf.d file**

Assert the file contains `fzf --fish | source`, a `command -q fzf` guard, a `test "$end4pc_fzf_palette" -nt` refresh check, `set -gx FZF_CTRL_R_OPTS`, `set -gx FZF_CTRL_T_OPTS`, `set -gx FZF_ALT_C_OPTS`, the three wrapper functions and the six `bind` lines, and no `--preview` string.

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m pytest tests/test_fish_history_theme.py -v`
Expected: FAIL — the conf.d file does not exist yet.

- [ ] **Step 3: Implement `dots/.config/fish/conf.d/fzf-history.fish`**

Set state/generator paths; define a static dark Material fallback string; define `__end4pc_fzf_refresh` to run the generator only when the palette is newer than the options file (or the file is absent), then load the one-line file into `__end4pc_fzf_common`. Guard everything with `command -q fzf`; if missing, return without binding so native Ctrl+R stays. Otherwise `fzf --fish | source`, set `FZF_CTRL_T_OPTS` / `FZF_ALT_C_OPTS` from the common options, bind wrappers for `\cr`, `\ct`, `\ec` (default and insert modes). The history wrapper sets `FZF_CTRL_R_OPTS` to common options plus `--border-label=HISTORY --prompt=⌕`, then calls `fzf-history-widget`. Respect fzf's `FZF_CTRL_T_COMMAND` / `FZF_ALT_C_COMMAND` opt-out convention: only rebind when those are unset or non-empty.

- [ ] **Step 4: Run tests and a real-fish check**

Run: `python3 -m pytest tests/test_fish_history_theme.py -v` then `fish -i -c 'source dots/.config/fish/conf.d/fzf-history.fish; functions -q __end4pc_fzf_refresh; and functions -q fzf-history-widget'`
Expected: PASS; fish prints no errors (the second command needs `fzf` on PATH — skip with a clear message if absent).

- [ ] **Step 5: Commit**

```bash
git add dots/.config/fish/conf.d/fzf-history.fish tests/test_fish_history_theme.py
git commit -m "feat: theme fzf fish history widgets from the end4-pC palette"
```

### Task 3: Installer wiring and docs

**Files:**
- Modify: `install-system.sh` (pacman package list), `install.sh` (post-deploy generation and smoke checks), `README.md` (fish section)
- Test: `tests/test_fish_history_theme.py` (extend)

**Interfaces:**
- Consumes: generator CLI from Task 1 and conf.d filename from Task 2.
- Produces: `fzf` present in the managed package list; a post-deploy call that writes the options file; smoke checks for the conf.d file and options file.

- [ ] **Step 1: Write failing installer tests**

Assert `fzf` appears in the pacman `pkgs=(...)` array in `install-system.sh`; `install.sh` calls `fzf-theme.py` after `install_fish_config`; `install.sh` contains smoke checks for `~/.config/fish/conf.d/fzf-history.fish` and the generated options file; `README.md` mentions the Ctrl+R Material You history block.

- [ ] **Step 2: Run tests to verify they fail**

Run: `python3 -m pytest tests/test_fish_history_theme.py -v`
Expected: FAIL on the installer assertions.

- [ ] **Step 3: Modify the installer and README**

Add `fzf` to the pacman list beside `fish`. Extend `install_fish_config()` (or a dedicated helper called from the same deploy step) to run `python3 "$SCRIPT_DIR/scripts/colors/fzf-theme.py"` once with the target palette when it exists, without aborting install if it fails. Add smoke checks alongside the existing fish checks. Add a short README paragraph under the fish/CLI section describing Ctrl+R, Ctrl+T, Alt+C and the fallback.

- [ ] **Step 4: Verify installer syntax and tests**

Run: `bash -n install.sh && bash -n install-system.sh && python3 -m pytest tests/test_fish_history_theme.py -v`
Expected: no syntax errors; all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add install-system.sh install.sh README.md tests/test_fish_history_theme.py
git commit -m "feat: install and generate the Material You fish history theme"
```
