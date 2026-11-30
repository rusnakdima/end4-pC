# PiP move-after-unlock fix design

Date: 2026-11-30

## Intent

After unlocking the session, a browser Picture-in-Picture window plays video but cannot
be moved. The user wants it movable again, durably (surviving base-config sync), and
without reintroducing the removed theme LMB grab.

## Root cause

`~/.config/hypr/hyprland/rules.lua` contains an unconditional
`hl.window_rule({ match = { title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, pin = true })`.
A pinned Hyprland window cannot be moved. The theme's generated
`shellOverrides/windowMode.lua` only forces PiP `float`/`opaque`, so it never clears
the pin. The old dynamic PiP LMB grab was removed by user request and is absent from
live config; native drag has nothing to work with.

## Approach (C: confirm, then durable fix)

1. **Confirm** without code change: focus the PiP window and press `SUPER + P`
   (existing Window: Pin toggle). If it becomes movable, the pin is the cause.
   Also neutralize the `pin = true` PiP line in the live `rules.lua` and reload to
   verify the symptom disappears (user reloads).
2. **Durable fix in repo:** make `services/WindowMode.qml` emit `pin = false` for PiP
   windows in generated `shellOverrides/windowMode.lua`, so the override survives
   base-config sync. Add a regression assertion in `tests/shell-tests/tst_window_mode.qml`.

## Scope and non-goals

- Code change is confined to `services/WindowMode.qml` generator and its QML test.
- No new keybind, no LMB grab, no change to the removed `mouse:272` behavior.
- The live `rules.lua` edit is a diagnostic/verification step, not a repo commit.
- Out of scope for this doc: Google Tasks and voice-assistant verification tracks,
  which are test/gate passes over already-landed commits (no new design).

## What's left to the builder

- Confirm the exact generator location and the existing PiP float/opaque rule shape.
- Decide whether to key the override on `disableOpacity` (the existing PiP entry
  already sets `disableOpacity: true`) or add a dedicated `unpin` field. Prefer
  reusing the existing PiP rule entry so no schema change is needed.
- Add the `tst_window_mode.qml` assertion that generated output contains
  `pin = false` for the PiP match.
- Run `./tests/qml-compile-check.sh` and `./tests/functional-coverage.sh`.
