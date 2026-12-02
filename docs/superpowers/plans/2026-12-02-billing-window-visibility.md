# Billing Window Visibility Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Java Swing Billing window open floating/centered and add a keybind that pulls it to the active workspace on this dual-monitor Hyprland setup.

**Architecture:** The theme already generates both `~/.config/hypr/hyprland/keybinds.lua` (managed) and the user-owned `~/.config/hypr/custom/keybinds.lua` from `defaults/hyprland/keybinds.json`. Add a managed window rule, a `window.open` hook that re-centers after X11 re-applies geometry, and a raw keybind to the catalog so `sync.sh` regenerates them into the user-owned file; mirror all in `keybinds-snippet.lua` for the existing offline tests.

**Tech Stack:** Hyprland 0.57.2 Lua config, `sync.sh` keybind generator, Python unittest.

**Spec:** The approved design in conversation (2026-12-02), extended after live verification: rule `float=true, center=true` for class `kz-asdc-corba-clients-base-MainGUIApp`, a `window.open` hook that moves it to the active workspace and re-centers at 300ms/1500ms (X11 reapplies geometry after map), plus `SUPER+ALT+B` to move/focus/center it on demand.

## Global Constraints

- `~/.config/hypr/custom/` is user-owned; only the generated `custom/keybinds.lua` may be rewritten by `sync.sh`. User overlay `keybind-overlay.json` is never modified.
- Hyprland 0.57.2 Lua dispatchers must be wrapped with `hl.dispatch(...)`; verified live.
- Window class is exactly `kz-asdc-corba-clients-base-MainGUIApp`; regex must fully match.
- Combo `SUPER + ALT + B` is unused (`SUPER+B` sidebar, `SUPER+SHIFT+B` media prev).
- No changes to the billing app, launcher scripts, or `res.accentColor`.

## Review Focus

- Existing window opens on the launcher's workspace, not the viewed one — keybind must target `hl.get_active_workspace()`, not `"current"`.
- Xwayland offset puts centered X11 windows off-screen — `center=true` static rule must be applied at map time.
- Duplicate keybinds from main+custom generated files — keybind entry uses `source: "custom"` only.
- Generator overwrites user content — additions belong in the catalog (`customPreamble`, `binds`), not by hand-editing generated files.
- Wrong dispatcher form silently no-ops — all three calls use `hl.dispatch(...)`.

---

### Task 1: Add rule and keybind to the catalog and snippet

**Files:**
- Modify: `defaults/hyprland/keybinds.json`
- Modify: `defaults/hyprland/keybinds-snippet.lua`

**Interfaces:**
- Consumes: `customPreamble` and `binds` arrays in the catalog; `sync.sh` generator contract.
- Produces: managed block `end4-pC billing window visibility`, bind id `billing-to-current`, combo `SUPER + ALT + B`.

- [ ] **Step 1: Add the managed window-rule block to `customPreamble` in `keybinds.json`**

Block text (exact):
```lua
-- >>> end4-pC billing window visibility (managed by end4-pC)
-- Java Swing asks X11 to center the window; Hyprland's Xwayland offset puts it
-- off-screen on dual-monitor setups. Float and center it on the monitor.
hl.window_rule({ match = { class = "^kz-asdc-corba-clients-base-MainGUIApp$" }, float = true, center = true })
-- <<< end4-pC billing window visibility
```

- [ ] **Step 2: Add a raw bind entry to `binds` in `keybinds.json`**

Fields: `id: "billing-to-current"`, `source: "custom"`, `category: "Window"`, `combo: "SUPER + ALT + B"`, `description: "Window: Bring Billing to active workspace"`, `dispatch: {kind: "raw", code: ...}`, and `code` with the same Lua:
```lua
hl.bind("SUPER + ALT + B", function()
    local target = "class:kz-asdc-corba-clients-base-MainGUIApp"
    hl.dispatch(hl.dsp.window.move({ workspace = hl.get_active_workspace(), follow = false, window = target }))
    hl.dispatch(hl.dsp.focus({ window = target }))
    hl.dispatch(hl.dsp.window.center())
end, { description = "Window: Bring Billing to active workspace" })
```

- [ ] **Step 3: Mirror both in `defaults/hyprland/keybinds-snippet.lua`**

- [ ] **Step 4: Validate JSON and run the offline test suite**

Run: `python3 -m json.tool defaults/hyprland/keybinds.json >/dev/null && python3 -m unittest tests.test_peek_keybind -v`
Expected: both pass.

### Task 2: Pin the new behavior with tests

**Files:**
- Create: `tests/test_billing_window.py`

**Interfaces:**
- Consumes: catalog and snippet paths from `test_peek_keybind.py`.

- [ ] **Step 1: Write tests asserting rule, bind, combo, and snippet mirror**

Assertions: `customPreamble` contains `end4-pC billing window visibility` and the exact class regex with `float = true, center = true`; exactly one bind with combo `SUPER + ALT + B` and id `billing-to-current` and `source == "custom"`; its raw code contains all three `hl.dispatch(...)` calls; snippet contains the same marker, regex, and combo.

- [ ] **Step 2: Run the new tests**

Run: `python3 -m unittest tests.test_billing_window -v`
Expected: PASS.

### Task 3: Regenerate user config and verify live behavior

**Files:**
- Generated: `~/.config/hypr/hyprland/keybinds.lua`, `~/.config/hypr/custom/keybinds.lua`

- [ ] **Step 1: Dry run sync**

Run: `cd /mnt/Other/THEMES/end4-pC && ./sync.sh --dry-run --check`
Expected: no errors, reports the keybind files would be regenerated.

- [ ] **Step 2: Apply sync and reload Hyprland**

Run: `bash sync.sh && hyprctl reload`
Expected: both generated files contain the new marker, rule, and bind.

- [ ] **Step 3: Verify the bind sequence live**

Run the three dispatchers from the bound function via `hyprctl eval` after moving the Billing window to another workspace.
Expected: `hyprctl clients` shows Billing on the active workspace with centered coordinates.

- [ ] **Step 4: Verify the static rule on a freshly mapped window**

Relaunch the worktree client and inspect `hyprctl clients` for Billing: `floating: 1`, centered on the visible monitor.
