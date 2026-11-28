# Fast User Switching from the Lock Screen

## Intent

The user wants Windows-style fast user switching: lock the current session, switch to
another user through SDDM, keep the locked session and all of its applications alive,
and later return to it. The non-negotiable requirement is that switching must not
terminate or replace the locked session.

## Decisions

- Authentication for the second user happens in the already-patched SDDM greeter
  (free-form "Other user" name). No new PAM code is added to the shell.
- The themed lock screen shows an always-visible, SDDM-style user list above the
  password field, using the same visual language as the greeter (circular avatars,
  highlighted current row, 58px rows). A "Switch user" button remains in the right
  toolbar as a shortcut that focuses the password field. The list shows
  existing seat0 sessions of other users (from `loginctl list-sessions --json=short`)
  and normal accounts (from `getent passwd`, UID 1000–65533). Activating an existing
  session uses `loginctl activate <session-id>`; choosing a user without a session
  (or **Other user…**) calls `org.freedesktop.DisplayManager.Seat.SwitchToGreeter`
  on the system D-Bus. If logind refuses activation, the greeter is used as fallback.
  Nothing here restarts SDDM or changes its configuration.
- The `WlSessionLock` stays held, so returning to the session shows the lock screen
  again. Return is via the greeter's session list or `loginctl activate <session-id>`.
- SDDM creates a new VT for the new Wayland session, so the original session's
  processes keep running. Verify `ReuseSession=true` is not enabled on the target
  machine; that option is broken for multiple sessions upstream.
- Opening the list requires no password: it never unlocks anything. The original
  guarded `ActionEnum.SwitchUser` path remains in `LockScreen.qml` as a fallback.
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
