# Fast User Switching from the Lock Screen

## Intent

The user wants Windows-style fast user switching: lock the current session, switch to
another user through SDDM, keep the locked session and all of its applications alive,
and later return to it. The non-negotiable requirement is that switching must not
terminate or replace the locked session.

## Decisions

- Authentication for the second user happens in the already-patched SDDM greeter
  (free-form "Other user" name). No new PAM code is added to the shell.
- The themed lock screen gets a "Switch user" button in its right toolbar. It asks
  SDDM to show the greeter by calling `org.freedesktop.DisplayManager.Seat.SwitchToGreeter`
  on the system D-Bus. It does **not** restart SDDM, change SDDM configuration, or
  unlock the current session.
- The `WlSessionLock` stays held, so returning to the session shows the lock screen
  again. Return is via the greeter's session list or `loginctl activate <session-id>`.
- SDDM creates a new VT for the new Wayland session, so the original session's
  processes keep running. Verify `ReuseSession=true` is not enabled on the target
  machine; that option is broken for multiple sessions upstream.
- The button uses the existing password-guarded toolbar-button pattern: with the
  default `requirePasswordToPower: false` it switches in one click; when that
  security option is enabled, the current user's password arms the action.
- A config option `lock.showSwitchUser` (default true) controls visibility, exposed
  in Settings → Dock & Lock. Strings go through `Translation.tr`.
- With `lock.useHyprlock: true` the themed lock screen is not shown, so this button
  is unavailable there; switching can still be done from the greeter by other means.
  This limitation is documented in the testing instructions.

## Goals

- Switch from a locked session to a new user session without losing the locked session.
- Return to the locked session afterwards.

## Non-goals

- Authenticating a different user inside the Quickshell lock UI.
- Modifying `sddm.conf`, restarting SDDM, or replacing the existing greeter theme.
- Unlocking the current session as part of the switch.

## Constraints

- No SDDM daemon restart and no overwrite of device-local SDDM config.
- System D-Bus method path: `/org/freedesktop/DisplayManager/Seat0`,
  interface `org.freedesktop.DisplayManager.Seat`, method `SwitchToGreeter`.
- Commit with a conventional commit message.
