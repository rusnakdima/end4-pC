# Fish Ctrl+R Material You history block for end4-pC (2026-12-09)

## Intent

In the fish shell inside kitty, pressing Ctrl+R opens a beautiful block-style
history browser that matches the rest of the desktop: Material 3 Expressive
colours derived from the current wallpaper. Ctrl+T file search and Alt+C
directory jump get the same look. The feature ships with the end4-pC installer.

## Goals / non-goals

- Goals: wallpaper-following Material You palette, block UI with live query,
  highlighted selection and fzf's built-in timestamp strip/preview, ships with
  the theme, graceful fallback to fish's native Ctrl+R when fzf is absent.
- Non-goals: no Hyprland keybind changes, no vi-mode bindings, no custom TUI or
  hand-parsed history, no hardcoded hex colours in the shipped fish config.
  Fish history does not store exit status, so the mockup's `exit 0` strip is not
  promised; fzf's timestamp prefix and preview are used instead.

## Constraints / findings

- Palette source: `${XDG_STATE_HOME:-~/.local/state}/quickshell/user/generated/colors.json`.
- `scripts/colors/omp-theme.py` is the precedent for generating a theme from
  those tokens with fallbacks and atomic writes.
- `fzf --fish | source` provides `fzf-history-widget` (Ctrl+R),
  `fzf-file-widget` (Ctrl+T) and `fzf-cd-widget` (Alt+C). `FZF_CTRL_R_OPTS`,
  `FZF_CTRL_T_OPTS` and `FZF_ALT_C_OPTS` are read when the widgets run.
- fzf clears `FZF_DEFAULT_OPTS_FILE` inside those widgets, so the theme must be
  passed through the three `*_OPTS` variables.
- The history widget adds its own preview only if no `--preview` option is
  present: generated options must never include one.
- `install.sh` → `install_fish_config()` rsyncs `dots/.config/fish/` and fish
  auto-sources `conf.d/*.fish`. Scripts live in the checkout at
  `~/.config/quickshell/end4-pC/scripts/`.

## Approaches

1. **Chosen:** full fzf fish integration with thin wrappers that reload a
   generated options file before delegating to the official widgets. One
   palette source, live wallpaper updates, no forked widget code.
2. Ctrl+R only — leaves Ctrl+T / Alt+C alone but was not what the user picked.
3. Custom fish/Python TUI — rejected; fzf already implements the interaction.

## Design

- `scripts/colors/fzf-theme.py`: map Material tokens to fzf colour roles and
  write a one-line options file atomically; keep the last good file when the
  palette is missing or unparsable.
- `dots/.config/fish/conf.d/fzf-history.fish`: guard with `command -q fzf`,
  source `fzf --fish | source`, refresh options on palette mtime change, set
  the three `*_OPTS` variables, and bind wrappers for `\cr`, `\ct`, `\ec`
  in default and insert modes. Static dark Material fallback before the first
  generated file exists.
- `install-system.sh`: add `fzf` to managed pacman packages.
- `install.sh`: generate once at deploy time; smoke-check the conf.d file and
  generated options file.
- Tests cover token mapping, safe fallback, no `--preview`, conf.d wiring and
  installer wiring.

## Left to builder

Tune height/padding after seeing it in kitty and confirm the installed fzf
version supports `--fish`.
