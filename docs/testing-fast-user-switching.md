# Testing fast user switching

The themed lock screen has a **Switch user** button (`switch_account`) in the
right toolbar, between sleep and power. It opens a small user list. Picking a
user either activates their existing session or asks SDDM for its greeter, so
you can log in as that user. Your locked session is never unlocked and its apps
keep running.

## Before you start

- SDDM must be running (`systemctl status sddm`). No SDDM restart or config
  change is needed.
- Check `ReuseSession` in `/etc/sddm.conf` or `/etc/sddm.conf.d/*.conf`: it must
  not be `true`.
- This is the **Quickshell** lock screen. With `lock.useHyprlock` enabled the
  themed lock screen (and this button) is not used.
- The button can be hidden with **Settings → Dock & Lock → Lock screen → Show
  Switch user button** (`lock.showSwitchUser`, default `true`).
- To test logging in as a genuinely different user, that user must exist
  (`useradd -m otheruser` and set a password). The list reads real accounts
  with UID 1000–65533.

## Test 1 — open the user list

1. Lock the screen (Super+L, or the lock icon in the bar).
2. Click the **switch_account** icon in the right toolbar. The password field
   does not need to be filled.
3. A panel appears above the password field. It refreshes every 5 seconds and
   shows:
   - existing seat0 sessions of other users (click to activate that session);
   - all normal users on the system (click to open the SDDM greeter for that
     user);
   - **Other user…**, which always opens the SDDM greeter.
4. Press **Escape** or click the icon again to close the panel. Unlock
   normally with your password.

**Expected:** opening and closing the list does not unlock the session, and
your apps are untouched.

## Test 2 — switch to another user

1. Open the user list as above and choose a user other than your own, or
   **Other user…**.
2. SDDM's greeter appears (on another virtual terminal). Log in with that
   user's name and password. The greeter has a free-form "Other user" field.
3. Confirm the second user gets a fresh desktop session.
4. Return to your original session either from the greeter's session list, or
   from the second user with `loginctl list-sessions` followed by
   `sudo loginctl activate <session-id>` for your original session.
5. Unlock with your own password.

**Expected:** all windows from before the switch are still open in the same
state. Nothing was logged out.

## If something goes wrong

- **No panel appears:** check `lock.showSwitchUser` and that you are on the
  Quickshell lock screen, not hyprlock.
- **Panel is empty apart from Other user…:** only your own account exists on
  the machine, or `getent passwd` has no other UID ≥ 1000 account with a real
  shell.
- **A row reports an error:** the panel shows the command's message in red.
  For an existing session, activation falls back to the greeter automatically.
- **Greeter does not appear:** check SDDM is active and that
  `dbus-send --system --dest=org.freedesktop.DisplayManager
  /org/freedesktop/DisplayManager/Seat0
  org.freedesktop.DisplayManager.Seat.SwitchToGreeter` succeeds from a terminal.
- **The original apps are gone:** that is not the intended behavior. Report it
  with `loginctl list-sessions` output from before and after the switch.
