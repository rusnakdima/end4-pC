# Overview, PiP-after-unlock and notification-timeout fixes — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restore the Super+Tab overview and apps-in-workspaces after the crash-load fix,
make PiP windows never get stuck after lock/unlock, and make the notification timeout
setting actually apply on this device.

**Architecture:** Three independent tracks. Track 1 fixes the overview/workspaces regression
by re-registering the CompositorGlobalShortcut and ensuring the overview IPC/state is
wired. Track 2 removes the lock-surface input delay and restores focus on unlock so PiP
stays interactive. Track 3 traces why the notification timeout config value is not being
read (likely a stale persisted setting or a wrong config key) and fixes the read path.

**Tech Stack:** QML/Qt Quick (Quickshell), Hyprland keybinds, Quickshell persistent settings.

**Spec:** none yet — this plan is derived from the user's reported regressions.

## Global Constraints

- Never kill, shut down, reload Hyprland or Quickshell during verification; the user
  reloads after sync.
- Run `./sync.sh --no-reload` after code changes so the live config picks them up.
- Pre-existing untracked files must not be staged.

## Review Focus

- Super+Tab must open the overview and show apps per workspace again.
- PiP must be touchable and movable immediately after unlock without respawning.
- Changing the notification timeout in Settings must change popup duration live.

---

### Task 1: Restore overview (Super+Tab) and apps in workspaces

**Files:**
- Inspect: `modules/ii/overview/Overview.qml`, `modules/waffle/taskView/WaffleTaskView.qml`,
  `services/Overview.qml` (if any), keybinds catalog entry `overviewWorkspacesToggle`.
- Modify: whichever file lost the registration in the crash-load fix.

**Interfaces:**
- Consumes: `Config.options.overview.enable`, `GlobalStates.overviewOpen`.
- Produces: working `quickshell:overviewWorkspacesToggle` shortcut + visible apps.

- [ ] **Step 1: Reproduce** — run `qs -c end4-pC`, press Super+Tab, confirm nothing opens.
- [ ] **Step 2: Check registration** — verify `overviewWorkspacesToggle` CompositorGlobalShortcut
  is still present and `overview.enable` is true in the live config.
- [ ] **Step 3: Restore** — re-add the missing registration / wire the overview state.
- [ ] **Step 4: Sync + verify** — `./sync.sh --no-reload`, reload, test Super+Tab.

---

### Task 2: PiP never locks (theme-level fix)

**Files:**
- Modify: `modules/common/panels/lock/LockScreen.qml` (sessionLockSurface Loader opacity),
  `modules/ii/lock/Lock.qml` (unlock path focus restore).

**Interfaces:**
- Consumes: `GlobalStates.screenLocked`, `Hyprland.dispatch`.
- Produces: PiP interactive immediately after unlock.

- [ ] **Step 1: Remove the opacity Behavior** on the lock surface Loader so it is destroyed
  instantly on unlock (no lingering transparent full-screen surface).
- [ ] **Step 2: On unlock, dispatch focus** to the last window
  (`hyprctl dispatch 'hl.dsp.focus({ last = true })'`) via `Qt.callLater`.
- [ ] **Step 3: Sync + verify** — lock, unlock, confirm PiP is touchable/movable.

---

### Task 3: Notification timeout applies on this device

**Files:**
- Inspect: `services/Notifications.qml` (timeout read path), `modules/ii/settings/pages/NotificationsConfig.qml`,
  live config store.
- Modify: the read path or the persisted value.

**Interfaces:**
- Consumes: `Config.options.notifications.timeout`.
- Produces: popup duration changes when the setting changes.

- [ ] **Step 1: Inspect** — check whether the live config store has a stale `notifications.timeout`.
- [x] **Step 2: Fix read path** — `Notifications.qml` now normalizes sub-1000 values as
  seconds, so a stale persisted `timeout: 120` (seconds) is treated as 120000ms.
  Persisted config also corrected to 120000.
- [ ] **Step 3: Sync + verify** — change timeout in settings, confirm popup duration changes.

---

### Task 4: Full gates

- [ ] **Step 1: Run Python + QML suites** and confirm no new failures.
- [ ] **Step 2: Commit** the fixes.
