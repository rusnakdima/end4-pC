# Touchpad 3/4/5-finger tap ripple (evdev observer) — design

## Intent

The existing **Mouse click ripple** (Settings → Tools → Overlay, `Super+Shift+H`)
shows a ring for left/right mouse clicks, and since the gesture extension also
for `Alt + 3/4/5-finger` swipes and plain 5-finger swipes. The user wears the
tap form: **3, 4 and 5-finger taps (press without moving) must show the same
ring** (3 = green, 4 = blue, 5 = purple). Alt+swipe never worked well for them
— holding Alt on the keyboard while swiping a touchpad is impractical — so
taps need no modifier at all.

## Why evdev (verified on this machine, Hyprland 0.57.2)

- Native `hl.gesture` has no tap kind — only swipe/pinch directions
  (up/down/left/right/horizontal/vertical). Taps produced no callback.
- libinput `tap_to_click` only synthesizes clicks for 1/2/3 fingers
  (left/right/middle). **4/5-finger taps generate no event at all**, so no
  Hyprland bind can see them.
- The touchpad (`UNIW0001:00 093A:0255 Touchpad`, `/dev/input/event9`) exposes
  full multitouch: `ABS_MT_SLOT` (0–4), `ABS_MT_TRACKING_ID`,
  `ABS_MT_POSITION_X/Y` (0–1500 / 0–927, resolution 12/unit-mm), plus
  `BTN_TOOL_QUADTAP/QUINTTAP`. Events can be *observed* without grabbing.
- The user is in the `input` group and `python-evdev` is installed, so a
  small user-service observer needs no root and no new privileged daemon.

## Design

1. **Observer daemon** `scripts/touchpad-tap-ripple.py` (python-evdev,
   stdlib only besides evdev):
   - Finds the touchpad by capability, not path: device name contains
     `touchpad` (case-insensitive) and exposes `ABS_MT_TRACKING_ID`.
     Re-scans if the device disconnects (logs and retries, `Restart=always`
     plus in-process rescan).
   - Never grabs the device (`grab()` is never called): Hyprland and apps
     keep receiving every event exactly as today. The daemon only watches.
   - Per-slot contact tracking: slot becomes active on valid
     `ABS_MT_TRACKING_ID`, records first timestamp (`ev.timestamp()`) and
     start position; palm-type slots (`ABS_MT_TOOL_TYPE != MT_TOOL_FINGER`
     when reported) are ignored.
   - **Tap classification** when the last contact releases:
     peak simultaneous fingers ∈ {3,4,5}, total duration
     (first-down → last-up) ≤ 300 ms, and every finger's displacement from
     its start point ≤ ~6 mm (computed from the axis resolution; 12/mm here
     → ~72 raw units). Anything that moved (swipe/pinch/drag) or lasted
     longer (hold/physical click) is not a tap.
   - On tap: run `hyprctl dispatch global quickshell:mouseClickRipple:fingerN`
     — the same shortcuts the Lua swipe hooks already use. The QML service
     (`MouseClickHighlight`) still gates on the Settings toggle, so with
     ripple off the daemon's dispatch is a harmless no-op.
   - CLI: `--device` (name/path override), `--max-ms`, `--max-mm`,
     `--dry-run` (print classifications instead of dispatching, for
     calibration), `--verbose`.
2. **User unit** `systemd/user/end4pc-touchpad-tap-ripple.service`,
   modelled on `end4pc-headset-voice.service`:
   `ExecStart=/usr/bin/python3 %h/.config/quickshell/end4-pC/scripts/touchpad-tap-ripple.py`,
   `Restart=always`, `RestartSec=3`.
3. **Deploy wiring** following the lock-guard pattern in `install.sh`:
   install the unit into `~/.config/systemd/user/` and enable it via a
   `default.target.wants` symlink (works when installing as root for another
   user). Add `python-evdev` to the system package list in
   `install-system.sh` next to the other Python packages.
4. **Tests** `tests/test_touchpad_tap_ripple.py`: the classifier as a pure
   function fed synthetic slot-event sequences — 3/4/5-finger quick taps
   classify to `finger3/4/5`; a swipe (large displacement), a hold (>300 ms),
   a 2-finger tap, and a staggered/mixed sequence classify to nothing.
   Static tests pin the unit file, the dispatch name, and the no-grab rule,
   mirroring `test_mouse_click_highlight.py::MouseClickGestureTest`.
5. **Docs**: extend the README ripple paragraph and the
   `2026-12-06-mouse-click-highlight-design.md` touchpad section with the
   tap path.

## Non-goals

- No 1/2-finger handling: libinput already turns those into left/right
  clicks, which already ripple via the `mouse:272/273` binds.
- No physical-click ripple (a long 3-finger *press* is a hold, not a tap).
- No change to click delivery: taps still reach apps exactly as before
  (3-finger tap = middle click continues to work).
- hyprgrass plugin considered and rejected: it targets touchscreen input,
  is alpha-stage, and needs a hyprpm build — the evdev observer is smaller
  and uses only already-installed pieces.

## Live verification (user taps)

1. Enable **Mouse click ripple** in Settings.
2. Tap 3 / 4 / 5 fingers → green / blue / purple ring at the pointer.
3. Swipe or hold 3–5 fingers → no ring from the tap path.
4. Toggle ripple off (`Super+Shift+H`) → taps show nothing.
5. `journalctl --user -u end4pc-touchpad-tap-ripple` stays clean.
