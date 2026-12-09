# Fish cursor navigation for end4-pC (2026-12-09)

## Intent

In the fish shell running inside kitty, make cursor motion follow shell tokens:

- `Alt+Left` / `Alt+Right` move one **path component** at a time (e.g. `/home/user/proj` visited component by component).
- `Ctrl+Left` / `Ctrl+Right` move one **whitespace-delimited word** at a time.
- `Shift+Left` / `Shift+Right` move one **full command segment** at a time — a fish token, so a whole quoted argument or a whole path is one unit.
- The Alt behaviour must be automatic — no mode, toggle, or manual path detection.

## Goals / non-goals

- Goals: zero dependencies, ships with the theme, works in the default fish key-binding mode.
- Non-goals: no Hyprland/desktop keybind changes, no vi-mode-specific bindings, no custom `commandline -C` helper.

## Constraints / findings

- fish 4.9.3 ships `backward-path-component` / `forward-path-component` and
  `backward-bigword` / `forward-bigword` as built-in input functions. These implement the
  requested motions and fall back to word motion automatically outside paths.
- Verified in a pty with fish 4.9.3: on `cd /home/user/proj`, Alt+Left moves the cursor
  `18 -> 14 -> 9 -> 4 -> 3` (one path component per press); on `echo hello world`,
  Alt+Left moves `16 -> 11 -> 5 -> 0` (automatic word fallback). Ctrl+Left jumps a whole
  whitespace-delimited token.
- kitty 0.51 default (legacy) keyboard encoding: Alt+arrow = `CSI 1;3 {C,D}`,
  Ctrl+arrow = `CSI 1;5 {C,D}`, Shift+arrow = `CSI 1;2 {C,D}` (modifier value is
  1 + modifier bits: shift=1, alt=2, ctrl=4), per the official kitty
  keyboard-protocol docs. Fish already uses `\\e\\[1\\;3C/D` for its default
  Alt+arrow bindings; `1;2` was unbound.
- `install.sh` → `install_fish_config()` rsyncs `dots/.config/fish/` into
  `~/.config/fish/`; fish auto-sources `conf.d/*.fish`.

## Approaches

1. **Chosen:** a `conf.d` file with four `bind` statements using fish's built-in input
   functions. Smallest, no custom code, keeps fish's autosuggestion behaviour.
2. Custom `commandline -C` helper functions — rejected: fish's built-ins already do
   path-component and bigword motion, including autosuggestion handling.
3. Rebind only Ctrl to word motion and leave Alt as `backward-word` — rejected: it does
   not provide path-segment movement, the core of the request.

## Design

Add `dots/.config/fish/conf.d/cursor-navigation.fish`, binding in the default mode:

| Sequence | Input function | Effect |
| --- | --- | --- |
| `\\e\\[1\\;3D` (Alt+Left) | `backward-path-component` | one path component left |
| `\\e\\[1\\;3C` (Alt+Right) | `forward-path-component` | one path component right |
| `\\e\\[1\\;5D` (Ctrl+Left) | `backward-bigword` | one whitespace-delimited word left |
| `\\e\\[1\\;5C` (Ctrl+Right) | `forward-bigword` | one whitespace-delimited word right |
| `\\e\\[1\\;2D` (Shift+Left) | `backward-token` | one full command token left (quotes kept together) |
| `\\e\\[1\\;2C` (Shift+Right) | `forward-token` | one full command token right |

Why token for Shift: measured on `rg -n "hello world" /home/user/proj | head -20`,
bigword splits the quoted argument at its inner space, while token motion keeps
`"hello world"` together — matching "full segments in command by spaces".

Validation: a unittest asserts the file exists and fish resolves all six bindings;
a pty test checks Alt path stepping, the plain-word fallback and Shift token stepping.
