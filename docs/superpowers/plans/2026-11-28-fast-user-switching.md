# Fast User Switching Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a "Switch user" action to the themed lock screen that sends the SDDM greeter over system D-Bus while keeping the locked session alive.

**Architecture:** `LockSurface.qml` gains a guarded toolbar button whose target action is a new `LockContext.ActionEnum.SwitchUser`. `LockScreen.qml` handles that action by running a `Process` that calls `SwitchToGreeter`, and returns before the normal unlock path so `GlobalStates.screenLocked` and the `WlSessionLock` remain set. Config/settings/translations expose the button.

**Tech Stack:** QML/QtQuick (Quickshell), `Quickshell.Io.Process`, system D-Bus via `dbus-send`, JSON translations.

**Spec:** `docs/superpowers/specs/2026-11-28-fast-user-switching-design.md`

## Global Constraints

- Do not restart SDDM or modify device-local `sddm.conf`.
- Do not unlock the current session when switching: never set `GlobalStates.screenLocked = false` for `SwitchUser`.
- D-Bus target: `dbus-send --system --dest=org.freedesktop.DisplayManager /org/freedesktop/DisplayManager/Seat0 org.freedesktop.DisplayManager.Seat.SwitchToGreeter`.
- Use `Translation.tr` for all new user-visible strings.
- Commit on a clean tree with a conventional commit message.

## Review Focus

- Clicking "Switch user" with a running app in the locked session: the greeter appears and the app is still there on return.
- Clicking while `requirePasswordToPower` is true: the action must still be reachable via the existing guarded-button flow.
- D-Bus call failure (no SDDM / different seat path): no crash, session remains locked.
- `useHyprlock: true`: no themed button is shown; no attempt to switch from a hidden surface.
- SDDM with `ReuseSession=true`: documented precondition, not silently assumed.

---

### Task 1: Config option, settings toggle, translations

**Files:**
- Modify: `modules/common/Config.qml` (lock section ~854)
- Modify: `modules/ii/settings/pages/DockLockConfig.qml` (~209)
- Modify: `translations/en_US.json`

**Interfaces:**
- Produces: `Config.options.lock.showSwitchUser` (bool, default true), read by Task 2.

- [ ] **Step 1: Add config property**

In the `property JsonObject lock` block, add `property bool showSwitchUser: true` next to `showToolbars`.

- [ ] **Step 2: Add settings switch**

In the "Lock screen" `GroupedList`, add a `ConfigSwitch` with `buttonIcon: "switch_account"`, `text: Translation.tr("Show Switch user button")`, bound to `Config.options.lock.showSwitchUser`.

- [ ] **Step 3: Add translation key**

Add `"Show Switch user button": "Show Switch user button",` to `translations/en_US.json`.

- [ ] **Step 4: Verify with grep**

Run: `grep -n "showSwitchUser" modules/common/Config.qml modules/ii/settings/pages/DockLockConfig.qml`
Expected: both files show the new property.

- [ ] **Step 5: Commit**

```bash
git add modules/common/Config.qml modules/ii/settings/pages/DockLockConfig.qml translations/en_US.json
git commit -m "feat(lock): add switch-user config option"
```

### Task 2: Switch-user action and D-Bus handoff

**Files:**
- Modify: `modules/common/panels/lock/LockContext.qml` (enum)
- Modify: `modules/ii/lock/LockSurface.qml` (~290, ~522)
- Modify: `modules/common/panels/lock/LockScreen.qml` (`onUnlocked`, new Process)

**Interfaces:**
- Consumes: `Config.options.lock.showSwitchUser` from Task 1.
- Produces: `LockContext.ActionEnum.SwitchUser`, a `switchUserButton` in the right toolbar, and a `switchUserProc` that calls SDDM.

- [ ] **Step 1: Add the enum value**

Change `enum ActionEnum { Unlock, Poweroff, Reboot }` to `enum ActionEnum { Unlock, Poweroff, Reboot, SwitchUser }` in `LockContext.qml`.

- [ ] **Step 2: Add the toolbar button**

In `LockSurface.qml`, insert between `sleepButton` and `powerButton`:

```qml
PasswordGuardedIconToolbarButton {
    id: switchUserButton
    visible: Config.options.lock.showSwitchUser
    text: "switch_account"
    targetAction: LockContext.ActionEnum.SwitchUser
}
```

- [ ] **Step 3: Add the confirm icon**

In the `confirmButton.icon.text` switch, add `case LockContext.ActionEnum.SwitchUser: "switch_account"`.

- [ ] **Step 4: Add the D-Bus Process**

In `LockScreen.qml`, add next to `unlockKeyringProc`:

```qml
Process {
    id: switchUserProc
    function switchToGreeter() {
        exec({ command: ["dbus-send", "--system", "--dest=org.freedesktop.DisplayManager",
                         "/org/freedesktop/DisplayManager/Seat0",
                         "org.freedesktop.DisplayManager.Seat.SwitchToGreeter"] })
    }
    onExited: (exitCode) => { if (exitCode !== 0) console.warn("Switch user: SDDM greeter request failed", exitCode) }
}
```

- [ ] **Step 5: Handle the action before unlock**

At the start of `LockContext.onUnlocked`, add:

```qml
if (targetAction === LockContext.ActionEnum.SwitchUser) {
    switchUserProc.switchToGreeter();
    return;
}
```

This must come before the Poweroff/Reboot checks and before `GlobalStates.screenLocked = false`.

- [ ] **Step 6: Verify statically**

Run: `grep -n "SwitchUser\|switchUserProc" modules/common/panels/lock/LockContext.qml modules/common/panels/lock/LockScreen.qml modules/ii/lock/LockSurface.qml`
Expected: all three files contain the new symbols, and `LockScreen.qml` contains no `screenLocked = false` inside the SwitchUser branch.

- [ ] **Step 7: Commit**

```bash
git add modules/common/panels/lock/LockContext.qml modules/common/panels/lock/LockSurface.qml modules/common/panels/lock/LockScreen.qml
git commit -m "feat(lock): switch user via SDDM greeter"
```

### Task 3: User testing instructions

**Files:**
- Create: `docs/testing-fast-user-switching.md`

**Interfaces:**
- Consumes: the behavior from Tasks 1–2.

- [ ] **Step 1: Write the guide**

Include: precondition (SDDM running, `ReuseSession` not true); steps to lock, click the new button, log in as another user, verify the original session's apps survive, return via greeter session list or `loginctl activate`; expected result; failure notes (`useHyprlock`, `showSwitchUser`, failed D-Bus call).

- [ ] **Step 2: Commit**

```bash
git add docs/testing-fast-user-switching.md
git commit -m "docs: add fast user switching test guide"
```
