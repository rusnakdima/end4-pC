# Touchpad 3/4/5-Finger Tap Ripple Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 3/4/5-finger touchpad taps (press without moving) show the existing Mouse click ripple ring, via a non-consuming evdev observer daemon.

**Architecture:** A small python-evdev user service observes the touchpad's multitouch slots, classifies a completed contact sequence as a tap (peak 3–5 fingers, ≤300 ms, ≤~6 mm movement), and dispatches the already-existing `quickshell:mouseClickRipple:fingerN` global shortcuts. Hyprland and apps keep receiving all events unchanged; the QML service still gates on the Settings toggle.

**Tech Stack:** Python 3 + python-evdev, systemd user units, hyprctl dispatch, unittest (repo style).

**Spec:** `docs/superpowers/specs/2026-12-14-touchpad-tap-ripple-design.md`

## Global Constraints

- Existing shortcut names are reused verbatim: `quickshell:mouseClickRipple:finger3|finger4|finger5` (already registered in `services/MouseClickHighlight.qml`, already dispatched by the Lua swipe hooks in `scripts/hyprland/patch-click-gestures.py`). No new QML, no new config options, no new colors (finger3 green / finger4 blue / finger5 purple already exist).
- The daemon must never grab the device and never consume input: no `grab()` call anywhere in the script.
- Tap thresholds from the spec: duration ≤ 300 ms (first finger down → last finger up), per-finger displacement ≤ ~6 mm converted with the axis resolution (12 units/mm on the reference device → 72 raw units).
- Device is found by capability + name, never by hardcoded `/dev/input/eventN` path: name contains `touchpad` (case-insensitive) AND `ABS_MT_TRACKING_ID` is present.
- Only python-evdev beyond the stdlib; `python-evdev` is added to the pacman list in `install-system.sh`.
- Deploy follows the lock-guard pattern (`install.sh:358`): unit installed to `~/.config/systemd/user/` plus a `default.target.wants` symlink, mirrored in `sync.sh` next to the lock-guard block (`sync.sh:1191`).

## Review Focus

- **Staggered finger landing:** real taps land fingers a few ms apart, not in the same frame — the window starts at the first finger down and the *peak* simultaneous count (3–5) decides, so a 3-finger tap whose fingers land 30 ms apart still counts, while a sequence that never has 3 down at once does not.
- **Finger roll during tap:** pressure makes a resting finger creep a few mm; displacement is measured per finger from its own start point with the 6 mm budget, so small creep still classifies as tap but a real swipe does not.
- **Swipe/hold confusion:** a 3-finger drag or a long 4-finger press must produce nothing — big displacement or >300 ms rejects.
- **Ripple toggled off:** the daemon keeps dispatching; the QML `activate()` no-ops when `mouseClickRipple` is false. The daemon must not error or log-spam in that state (dispatch itself still succeeds).
- **Device disconnect / service restart mid-touch:** tracker state must not stick — a gesture interrupted by disconnect classifies as nothing and the next sequence starts clean.

---

### Task 1: Tap classifier core (`TapTracker`) with synthetic-event tests

**Files:**
- Create: `scripts/touchpad-tap-ripple.py` (classifier part only; evdev loop arrives in Task 2)
- Test: `tests/test_touchpad_tap_ripple.py`

**Interfaces:**
- Consumes: nothing.
- Produces:
  - `class TapTracker` with `__init__(self, max_ms: float = 300.0, max_move_units: float = 72.0)`, `feed(self, slot: int, active: bool, x: int, y: int, t_ms: float) -> int | None`, and `reset(self) -> None`.
  - `feed` semantics: tracks per-slot start position/time and max Euclidean displacement from start; gesture window starts at the first activation and tracks peak simultaneous active slots; when the active count returns to 0 it returns the peak finger count if peak ∈ {3,4,5} **and** `(last_up_t - first_down_t) <= max_ms` **and** every slot's max displacement ≤ `max_move_units`, otherwise `None`; state resets after every completed window.
  - `move_units_for_mm(mm: float, resolution: float) -> float` — `mm * resolution` when `resolution > 0`, else the `72.0` default (6 mm at 12 units/mm).
- The hyphenated filename is loaded in tests via `importlib.util.spec_from_file_location`, so the script stays importable without renaming.

- [ ] **Step 1: Write the failing tests**

```python
# tests/test_touchpad_tap_ripple.py — load module by path, synthetic sequences:
def tap_events(fingers, duration_ms=120, move=0, stagger_ms=0):
    # downs: slots 0..fingers-1 at (500+i*100, 400), t = i*stagger_ms
    # optional move events mid-gesture, then all ups at t = duration_ms + last stagger
    ...

class TapTrackerTest(unittest.TestCase):
    def test_three_finger_tap_classifies(self): ...        # -> 3
    def test_four_finger_tap_classifies(self): ...          # -> 4
    def test_five_finger_tap_classifies(self): ...          # -> 5
    def test_staggered_three_finger_tap_classifies(self): ...  # 30 ms stagger -> 3
    def test_swipe_is_not_a_tap(self): ...                  # move=300 units -> None
    def test_hold_is_not_a_tap(self): ...                   # duration 600 ms -> None
    def test_two_finger_tap_is_ignored(self): ...           # -> None
    def test_small_creep_still_a_tap(self): ...             # move=40 units -> 3
    def test_never_simultaneous_is_not_a_tap(self): ...     # fingers never overlap -> None
    def test_tracker_resets_between_gestures(self): ...     # tap, then swipe -> 3 then None
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple -v`
Expected: FAIL (module/file not found or `TapTracker` undefined).

- [ ] **Step 3: Implement `TapTracker` and `move_units_for_mm` in `scripts/touchpad-tap-ripple.py`**

Scaffold the file with shebang, docstring (observer-only, no grab), the tracker, and a `if __name__ == "__main__": raise SystemExit(main())` stub that Task 2 fills in; `main()` may be a placeholder returning 0 for this task.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple -v`
Expected: PASS (all classifier tests).

- [ ] **Step 5: Commit**

```bash
git add scripts/touchpad-tap-ripple.py tests/test_touchpad_tap_ripple.py
git commit -m "feat(touchpad-tap): add tap classifier core for ripple daemon"
```

### Task 2: evdev observation loop, dispatch, and CLI

**Files:**
- Modify: `scripts/touchpad-tap-ripple.py` (add device discovery, event loop, dispatch, `main()`)
- Test: `tests/test_touchpad_tap_ripple.py` (add static tests)

**Interfaces:**
- Consumes: `TapTracker`, `move_units_for_mm` from Task 1.
- Produces:
  - `find_touchpads() -> list` — every evdev device whose name contains `touchpad` (case-insensitive) and whose capabilities include `ABS_MT_TRACKING_ID`.
  - `dispatch_ripple(fingers: int) -> bool` — runs `hyprctl dispatch global quickshell:mouseClickRipple:finger{fingers}`, returns success; never raises.
  - `main(argv=None) -> int` — argparse: `--device` (name substring or `/dev/input/eventN` path override), `--max-ms` (float, default 300), `--max-mm` (float, default 6.0), `--dry-run` (log classifications, do not dispatch), `--verbose`.
  - Event translation: current slot from `ABS_MT_SLOT`; per-slot position from `ABS_MT_POSITION_X/Y`; activation from `ABS_MT_TRACKING_ID` (≥0 active, <0 released); slots whose `ABS_MT_TOOL_TYPE` is reported non-finger (`MT_TOOL_PALM`) are ignored; timestamps from `event.timestamp()` × 1000. On release-to-zero, `TapTracker.feed` returns the finger count → dispatch (or log in dry-run).
  - Resolution for `--max-mm` conversion comes from the device's `ABS_MT_POSITION_X` AbsInfo; fallback 12.
  - Device loss (read error / EOF) → log, reset tracker, rescan after a short sleep; loop until killed.

- [ ] **Step 1: Write the failing static tests**

Append to `tests/test_touchpad_tap_ripple.py`:

```python
class TapRippleDaemonWiringTest(unittest.TestCase):
    def test_dispatch_uses_existing_finger_shortcuts(self): ...  # 'hyprctl', 'dispatch', 'global', 'quickshell:mouseClickRipple:finger'
    def test_daemon_never_grabs_the_device(self): ...            # 'grab()' not in source
    def test_device_is_matched_by_capability_not_event_path(self): ...  # 'ABS_MT_TRACKING_ID' and 'touchpad' in source
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple -v`
Expected: FAIL (`dispatch_ripple` / wiring strings absent).

- [ ] **Step 3: Implement the evdev loop in `scripts/touchpad-tap-ripple.py`**

Use `evdev.InputDevice` + `select`/blocking `read_events` per device; multiple matched devices each get their own tracker. Keep the loop deliberately boring: translate events → `tracker.feed(...)` → on non-None result call `dispatch_ripple` (skip when `--dry-run`, log the classification when `--verbose` or dry-run).

- [ ] **Step 4: Run tests, then smoke the daemon in dry-run against the real touchpad**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple -v` → PASS.
Smoke (needs a human tapping; if unavailable, note it and defer to Task 4 live check):
`timeout 15 python3 scripts/touchpad-tap-ripple.py --dry-run --verbose`
Expected: daemon finds `UNIW0001:00 093A:0255 Touchpad`; 3/4/5-finger taps log classifications; swipes/holds log nothing.

- [ ] **Step 5: Commit**

```bash
git add scripts/touchpad-tap-ripple.py tests/test_touchpad_tap_ripple.py
git commit -m "feat(touchpad-tap): evdev observer daemon dispatching ripple shortcuts"
```

### Task 3: systemd unit, installer wiring, and package list

**Files:**
- Create: `systemd/user/end4pc-touchpad-tap-ripple.service`
- Modify: `install.sh` (new `install_touchpad_tap_ripple()` next to `install_lock_guard()` at line 358, called next to its call site at line 1788)
- Modify: `sync.sh` (mirror next to the lock-guard block at line 1191)
- Modify: `install-system.sh` (`pkgs=(...)` array in `install_packages()`, ~line 185)
- Test: `tests/test_touchpad_tap_ripple.py` (extend wiring tests)

**Interfaces:**
- Consumes: `scripts/touchpad-tap-ripple.py` from Task 2 (path referenced by the unit).
- Produces:
  - Unit modelled on `systemd/user/end4pc-headset-voice.service`: `ExecStart=/usr/bin/python3 %h/.config/quickshell/end4-pC/scripts/touchpad-tap-ripple.py`, `Restart=always`, `RestartSec=3`, `WantedBy=default.target`.
  - `install_touchpad_tap_ripple()` modelled on `install_lock_guard()`: install unit to `$TARGET_HOME/.config/systemd/user/`, symlink into `default.target.wants`, `chown` when root + `TARGET_USER`, `daemon-reload` + `enable --now` when installing for the current user.
  - `python-evdev` added to the pacman `pkgs` array with a one-line comment naming the consumer script.

- [ ] **Step 1: Write the failing wiring tests**

```python
def test_user_unit_runs_the_observer_script(self): ...   # unit text has ExecStart...touchpad-tap-ripple.py and Restart=always
def test_installer_deploys_and_enables_the_unit(self): ...  # 'end4pc-touchpad-tap-ripple' in install.sh and sync.sh, 'default.target.wants'
def test_python_evdev_is_a_declared_package(self): ...   # 'python-evdev' in install-system.sh
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple -v`
Expected: FAIL (unit/installer/package entries absent).

- [ ] **Step 3: Create the unit and wire install.sh, sync.sh, install-system.sh**

Copy the lock-guard install block shape; keep names fixed (`end4pc-touchpad-tap-ripple`) so re-runs are idempotent.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple tests.test_mouse_click_highlight -v`
Expected: PASS. Also `bash -n install.sh sync.sh install-system.sh`.

- [ ] **Step 5: Commit**

```bash
git add systemd/user/end4pc-touchpad-tap-ripple.service install.sh sync.sh install-system.sh tests/test_touchpad_tap_ripple.py
git commit -m "feat(touchpad-tap): ship user service and installer wiring"
```

### Task 4: Docs and live deployment on this machine

**Files:**
- Modify: `README.md:375` (extend the Mouse click ripple paragraph with the tap path)
- Modify: `docs/superpowers/specs/2026-12-06-mouse-click-highlight-design.md` (add the tap extension note)
- Modify: `docs/superpowers/specs/2026-12-14-touchpad-tap-ripple-design.md` (only if live calibration changes a threshold)

**Interfaces:**
- Consumes: Tasks 1–3 deliverables.
- Produces: a running `end4pc-touchpad-tap-ripple.service` on this machine and a user-verified live tap test. The daemon reads the script from the deployed checkout (`%h/.config/quickshell/end4-pC/scripts/`), so copy the final script there (the normal `sync.sh` path) before enabling.

- [ ] **Step 1: Update README and the 2026-12-06 spec note**

State: 3/4/5-finger *taps* (no movement, no modifier) also ripple via the `end4pc-touchpad-tap-ripple` user service; swipes unchanged.

- [ ] **Step 2: Deploy the unit on this machine and start it**

```bash
install -Dm644 systemd/user/end4pc-touchpad-tap-ripple.service ~/.config/systemd/user/end4pc-touchpad-tap-ripple.service
mkdir -p ~/.config/systemd/user/default.target.wants
ln -sfn ../end4pc-touchpad-tap-ripple.service ~/.config/systemd/user/default.target.wants/end4pc-touchpad-tap-ripple.service
cp scripts/touchpad-tap-ripple.py ~/.config/quickshell/end4-pC/scripts/touchpad-tap-ripple.py
systemctl --user daemon-reload && systemctl --user enable --now end4pc-touchpad-tap-ripple.service
systemctl --user status end4pc-touchpad-tap-ripple.service
```

Expected: unit active; journal shows the touchpad found.

- [ ] **Step 3: Live verification with the user (manual taps)**

Enable **Mouse click ripple** (Settings → Tools → Overlay or `Super+Shift+H`), then tap 3 / 4 / 5 fingers → green / blue / purple rings; swipe and hold → no tap-path ring; toggle ripple off → nothing. If a real tap misses, run one `--dry-run --verbose` session, compare printed duration/displacement against the 300 ms / 6 mm thresholds, and adjust the defaults in code (and the spec) before re-testing.

- [ ] **Step 4: Final test run**

Run: `cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_touchpad_tap_ripple tests.test_mouse_click_highlight -v`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add README.md docs/superpowers/specs/2026-12-06-mouse-click-highlight-design.md
git commit -m "docs(touchpad-tap): document 3/4/5-finger tap ripple"
```
