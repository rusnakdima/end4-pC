# Mouse click highlight (PowerToys-style ripple) — design

## Intent

Add a Settings toggle that shows a short animated ring at the pointer on every
left or right mouse press, so clicks are visible in demos, recordings and
screen shares. The user chose **ripple on each click** (nothing visible between
clicks). It is controlled both by a Settings switch and by a
**Super+Shift+H** toggle keybind (the same option, either way).

## Goals

- One toggle in Settings enables/disables the effect immediately.
- Left and right clicks are visually distinct (different colors).
- The ring appears at the real pointer position on the monitor that contains it.
- Clicking any app still works normally — the feature must not consume input.
- No monitor names or connector names anywhere in the feature.

## Non-goals / anti-goals

- No persistent circle or spotlight around the pointer (those were rejected).
- No click sound, keystroke display, or drawing on screen.
- No new system packages or privileged daemons.
- Do not change the existing "Find My Mouse" keybind or Screen Ruler.
- The two mouse binds must be `non_consuming` so mouse-only binds
  (`SUPER + mouse:272/273` move/resize) and right-click menus still work.

## Constraints

Official Hyprland docs confirm:
- Mouse buttons are `mouse:272` (primary) and `mouse:273` (secondary).
- `hl.bind(keys, dispatcher, { non_consuming = true })` runs the dispatcher
  *and* passes the event to the active window.
- `hyprctl -j cursorpos` reports the pointer position in global layout
  coordinates. Quickshell has no exported pointer-position type, and this repo
  already calls `hyprctl cursorpos` from `DesktopUtilities.qml` and
  `AdvancedPaste.qml`, so the same pattern is acceptable here.
- Global shortcuts in this shell are registered through `GlobalShortcut` in
  services and dispatched by name.

## Approaches considered

- **A — Hyprland non-consuming mouse binds + Quickshell ripple (chosen).** Two
  managed binds call a named global shortcut; the QML service reads cursor
  position and paints a short ripple on the pointer's monitor. No new process
  listens to inputs; clicks keep working. Cost: two global binds always exist,
  but their dispatcher is a no-op while the toggle is off.
- **B — evdev/libinput helper.** Read `/dev/input` directly for BTN_LEFT/RIGHT.
  Works outside Hyprland too, but needs input-group access, a background
  process, and device filtering (multiple mice). Rejected as too invasive.
- **C — fullscreen transparent input grab.** A layer surface that receives
  clicks and forwards them. Breaks drag, right-click menus and focus; rejected.

## Design

1. **Config.** Add `Config.options.overlay.mouseClickRipple` (bool, default
   `false`) in `modules/common/Config.qml`, under the existing `overlay`
   section. It is the only user-facing state.
2. **Settings.** Add one `ConfigSwitch` in the Overlay section of
   `modules/ii/settings/pages/ToolsConfig.qml`, bound to that option, with a
   translated label and icon. Add the English string and catalog entry.
3. **Keybinds.** Add three managed entries to `defaults/hyprland/keybinds.json`:
   `mouse:272` and `mouse:273`, each with `non_consuming = true` and a
   description, dispatching `quickshell:mouseClickRipple:left` /
   `...:right`; plus `SUPER + SHIFT + H` dispatching
   `quickshell:mouseClickRipple:toggle`, which flips the same config option.
   Generated binds must remain idempotent and must not shadow the existing
   `SUPER + mouse:272/273` move/resize binds.
4. **Service.** New `services/MouseClickHighlight.qml` singleton: registers
   `mouseClickRipple:left`, `mouseClickRipple:right` and
   `mouseClickRipple:toggle` global shortcuts, ignores click events when the
   option is off, and on trigger queries `hyprctl -j cursorpos` (one Process
   per click, no polling). It publishes the last click position, button and a
   monotonically increasing sequence number. `toggle` flips the config option.
5. **Overlay.** New `modules/ii/utilities/MouseClickRipple.qml` loaded from both
   panel families: a `PanelWindow` on the screen containing the cursor,
   `WlrLayershell.layer = Top`, `keyboardFocus = None`, empty input `Region`
   (click-through), drawing a ring that expands and fades over ~480 ms. Two
   theme colors: primary for left, secondary for right; radius starts ~12 px
   and grows to ~60 px. A new sequence restarts the animation, so fast
   repeated clicks each get their own ripple.
6. **Tests.** Static tests pin the config option, settings switch, all three
   keybinds (including `non_consuming`) and the click-through mask. Hosted shell
   tests verify the service ignores clicks while disabled, emits a distinct
   sequence per button, and that `toggle` flips the option. A Python test
   verifies generated bind code contains both mouse binds, the Super+Shift+H
   toggle and no monitor names. Live check: enable in Settings, click on the
   desktop and in an app, verify clicks still reach the app and a ring appears;
   move to the second monitor and repeat; press Super+Shift+H off and confirm
   no rings.

## Decisions made during implementation

- Ring color is the theme's `colPrimary` for primary (left) and `colSecondary`
  for secondary (right); no separate alpha property — the theme colors already
  carry their own opacity.
- One ring per click: a new `sequence` restarts the same animation instead of
  keeping a list, so fast repeated clicks cannot accumulate objects. Final
  constants: 120 px box (60 px radius), 480 ms grow + fade, 3 px border.
- The harness mirror directories are symlinks to the real `services/` and
  `modules/common/` trees, so only the real files are committed.

## Touchpad gesture extension (added after review)

`hl.gesture` supports 2–9 fingers natively, so no evdev helper is needed. The
user's plain 3-finger swipe/pinch and 4-finger workspace gestures were already
in use, so the new hooks use `mods = "ALT"` for 3/4/5 fingers to avoid
overriding them. Plain 5-finger swipe is free and gets a hook too. Each hook
calls a pcall-wrapped Lua function that dispatches
`quickshell:mouseClickRipple:finger3|4|5`; a failed dispatch shows a
notification instead of breaking the compositor callback. Each finger count
has its own config color (`mouseClickRippleFinger3Color` green,
`mouseClickRippleFinger4Color` blue, `mouseClickRippleFinger5Color` purple).

## Touchpad tap extension (added 2026-12-14)

`hl.gesture` has no tap kind and libinput synthesizes taps only for up to
3 fingers, so 3/4/5-finger *taps* (no movement) are observed by a small
evdev user service (`scripts/touchpad-tap-ripple.py`,
`end4pc-touchpad-tap-ripple.service`) that never grabs the device: it
classifies a completed contact sequence (peak 3–5 fingers, ≤300 ms,
≤~6 mm movement) and dispatches the same `finger3|4|5` shortcuts.
Design: `docs/superpowers/specs/2026-12-14-touchpad-tap-ripple-design.md`;
plan: `docs/superpowers/plans/2026-12-14-touchpad-tap-ripple.md`.

## What is left to the builder

- Nothing; live verification remains the user's own check.
