# Visual Diet + Super Hold Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move the video wallpaper out of the shell, disable the background ring visualizer, and restore the upstream Super-hold workspace HUD.

**Architecture:** The Hyprland key hook dispatches two Quickshell global shortcuts for Super press/release; `Workspaces.qml` turns the shared `superDown` state into the number overlay after the existing delay. The wallpaper config switches to the existing external `mpvpaper` supervisor, and the user overlay disables the visualizer.

**Tech Stack:** Hyprland 0.57 Lua keybinds, Quickshell 0.3 QML, Python `unittest` source tests.

**Spec:** `docs/superpowers/specs/2026-12-04-visual-diet-and-super-hold-design.md`

## Global Constraints

- Keep the upstream held state exactly: numbers on every workspace while the
  biggest-window app icons stay visible at `workspaceIconSizeShrinked`.
- Do not reintroduce bare `SUPER_L` / `SUPER_R` binds; they shadow Super combos.
- Keep tap-Super's 350 ms gate and combo suppression unchanged.
- The live user overlay is `~/.config/illogical-impulse/user-overrides.json`;
  never edit the generated `config.json` mirror.
- Deploy with `./sync.sh`, not by hand-copying files.

## Review Focus

- A Super press with another key already held (combo) must still dispatch the
  hold state but must not open the launcher.
- Releasing one of two Super keys must not leave `superDown` stuck true.
- Disabling `bar.autoHide.showWhenPressingSuper.enable` must not disable the
  workspace numbers.
- The external player must not be covered by an opaque shell poster.
- A failed `mpvpaper` start must fall back to the generated poster, not a black
  desktop.

---

### Task 1: Restore the Super-hold HUD

**Files:**
- Modify: `defaults/hyprland/keybinds.json` (tap-super preamble)
- Modify: `defaults/hyprland/keybinds-snippet.lua` (same block)
- Modify: `GlobalStates.qml` (release shortcut)
- Modify: `modules/ii/bar/Workspaces.qml` (decouple from auto-hide toggle)
- Test: `tests/test_super_hold.py`

**Interfaces:**
- Consumes: existing `quickshell:workspaceNumber` shortcut and
  `GlobalStates.superDown`.
- Produces: `quickshell:workspaceNumberRelease`, dispatched by Hyprland on
  Super release; sets `GlobalStates.superDown = false`.

- [ ] **Step 1: Write the failing test**

Create `tests/test_super_hold.py` with assertions that both keybind sources
contain `quickshell:workspaceNumber` and `quickshell:workspaceNumberRelease`
inside the tap-super block, that `GlobalStates.qml` defines the release
shortcut, and that `Workspaces.qml` no longer early-returns on
`showWhenPressingSuper.enable`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_super_hold -v`
Expected: FAIL on the missing release shortcut / disabled gate.

- [ ] **Step 3: Implement the key hook and QML**

In both keybind sources, inside `hl.on("input.keyboard.key", ...)`:

- on `state == 1` for code 133/134, dispatch
  `hl.dsp.global("quickshell:workspaceNumber")` only when
  `end4pcSuperPressAt == 0`;
- on `state == 0`, dispatch
  `hl.dsp.global("quickshell:workspaceNumberRelease")` before the tap check.

In `GlobalStates.qml`, add:

```qml
CompositorGlobalShortcut {
    name: "workspaceNumberRelease"
    description: "Clears the Super-hold state"
    onPressed: { root.superDown = false }
}
```

In `Workspaces.qml`, remove the `if (!...showWhenPressingSuper.enable) return;`
early return from `onSuperDownChanged` and keep the timer delay.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m unittest tests.test_super_hold -v`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add tests/test_super_hold.py defaults/hyprland/keybinds.json \
  defaults/hyprland/keybinds-snippet.lua GlobalStates.qml \
  modules/ii/bar/Workspaces.qml
git commit -m "fix(bar): restore Super-hold workspace numbers"
```

### Task 2: Move the wallpaper out of the shell by default

**Files:**
- Modify: `modules/common/Config.qml` (`inShellVideo` default)
- Modify: `defaults/system-config.json` (regenerated)
- Modify: `modules/ii/background/Background.qml` (unmap while the player runs)
- Modify: `services/LiveWallpaper.qml` (pause the player under the launcher)
- Test: `tests/test_visual_diet.py`

**Interfaces:**
- Consumes: `scripts/colors/switchwall.sh` reads
  `.background.inShellVideo`; `services/LiveWallpaper.qml` switches to
  `mpvAvailable` when false.
- Produces: default `inShellVideo = false`; the shell shows the poster when no
  external player is running, and the external player (if used) owns the clip.

- [ ] **Step 1: Write the failing test**

Create `tests/test_visual_diet.py` asserting
`Config.qml` contains `property bool inShellVideo: false` and
`defaults/system-config.json` parses to `background.inShellVideo == False`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_visual_diet -v`
Expected: FAIL (default is true).

- [ ] **Step 3: Implement the default**

Change the `inShellVideo` default to `false`, update its comment to describe
the external `mpvpaper` mode, then run:

```bash
python3 scripts/generate-system-config.py
```

Confirm the regenerated file changes only the `inShellVideo` value.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `python3 -m unittest tests.test_visual_diet -v`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add tests/test_visual_diet.py modules/common/Config.qml \
  defaults/system-config.json
git commit -m "perf(wallpaper): play the live wallpaper outside the shell"
```

### Task 3: Apply the changes to the live session

**Files:**
- Modify (live): `~/.config/illogical-impulse/user-overrides.json`

- [ ] **Step 1: Set the two live values**

```bash
jq '.background.inShellVideo = false
  | .background.widgets.visualizer.enable = false' \
  ~/.config/illogical-impulse/user-overrides.json > /tmp/end4-overrides.json
mv /tmp/end4-overrides.json ~/.config/illogical-impulse/user-overrides.json
```

- [ ] **Step 2: Deploy the repo changes**

Run: `./sync.sh`
Expected: sync completes, keybind files regenerated, `hyprctl reload` runs.

- [ ] **Step 3: Restore the video and start the external player**

```bash
jq '.background.wallpaperPath = "/home/dmitriy/Videos/Wallpapers/kurumi-goth-girl-date-a-live-moewalls-com.mp4"
  | .background.inShellVideo = false' \
  ~/.config/illogical-impulse/user-overrides.json > /tmp/eo.json
cat /tmp/eo.json > ~/.config/illogical-impulse/user-overrides.json
WAYLAND_DISPLAY=wayland-1 qs -c end4-pC ipc call wallpapers apply \
  "/home/dmitriy/Videos/Wallpapers/kurumi-goth-girl-date-a-live-moewalls-com.mp4"
```

Expected: `mpvpaper` runs with a `mpvpaper-*.sock`; `livewallpaper status`
reports `available: true`, `paused: false`.

- [ ] **Step 4: Verify the live state**

Run:

```bash
pgrep -a mpvpaper
hyprctl layers -j | jq -r 'to_entries[] | .value.levels | to_entries[] | .value[].namespace' | grep -x quickshell:background
WAYLAND_DISPLAY=wayland-1 qs -c end4-pC ipc call livewallpaper status
```

Expected: one `mpvpaper` process, **no** `quickshell:background` layer while
the player runs, and `available: true`. Open the launcher: `uiPaused: true`,
shell CPU stays below ~30%; close it: `uiPaused: false` and `paused` returns
to the pre-open value.

- [ ] **Step 5: Commit** — no repo files change in this task.

### Task 4: Final verification

- [ ] **Step 1: Offline verification**

```bash
python3 -m unittest tests.test_super_hold tests.test_visual_diet -v
python3 scripts/hyprland/validate_keybind_catalog.py
./tests/qml-compile-check.sh
./tests/run-shell-tests.sh
```

Expected: all pass (the shell tests' known pre-existing failures, if any, must
be the same count as before the change).

- [ ] **Step 2: Manual verification**

- Hold Super: numbers appear on all workspaces; app icons stay visible and
  shrink; release returns to the normal mixed state.
- Tap Super: launcher opens; Super+E and Super+Return still work.
- Super+drag a window: window moves/resizes; no launcher.
- Launcher with windows: opens without the previous stall.
- Ring visualizer is gone; cava stops while no panel needs it.
- The video plays through `mpvpaper`; the shell background layer is unmapped
  while it plays (desktop widgets are hidden, the bar clock remains).
- Opening the launcher pauses the clip and resumes it on close.

- [ ] **Step 3: Measure**

Sample `qs` main-thread CPU and `gpu_busy_percent` with music playing, before
and after; report the actual numbers.
