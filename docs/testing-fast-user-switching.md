# Testing fast user switching

This shell adds a **Switch user** button to the themed lock screen. It asks SDDM
for its greeter while your current lock stays in place, so your apps keep
running and you can come back to the same session.

## Before you start

- SDDM must be running as the display manager (`systemctl status sddm`).
  The button talks to SDDM over the system D-Bus; no SDDM restart or config
  change is needed.
- Check `ReuseSession` in `/etc/sddm.conf` or `/etc/sddm.conf.d/*.conf`. It must
  not be `true` (multiple sessions are broken with that setting).
- The button lives on the Quickshell lock screen. If
  `Config.options.lock.useHyprlock` is enabled, the themed lock screen (and
  therefore the button) is not used — switch back to the Quickshell lock to
  test this feature.
- The button can be hidden with **Settings → Dock & Lock → Lock screen → Show
  Switch user button** (`lock.showSwitchUser`, default `true`).

## Test 1 — switch to a second user without losing the first

1. Log in as your normal user. Open a few apps and leave them running
   (a terminal with a shell history and a browser tab are easy to check).
2. Lock the screen (Super+L, or the lock icon in the bar).
3. On the lock screen, find the **switch_account** icon in the right toolbar,
   between sleep and power.
   - If `lock.security.requirePasswordToPower` is enabled, clicking the icon
     arms the action; type your password and press Enter to confirm it.
   - Otherwise a single click performs the switch immediately.
4. SDDM's greeter should appear. Log in as a **different user** (the greeter has
   a free-form "Other user" name field).
5. Confirm the second user gets a fresh desktop session.
6. Return to the first user in either of two ways:
   - in the greeter, choose the existing session of the first user from the
     session list; or
   - from the second user, run `loginctl list-sessions`, then
     `sudo loginctl activate <session-id>` for the first user's session.
7. Unlock the first session with the first user's password.

**Expected:** all windows from step 1 are still open, in the same state. The
session was never logged out and no apps were killed.

## Test 2 — decline the switch

1. Lock the screen and click the switch_account icon, then click it again
   before confirming (with `requirePasswordToPower` enabled) or just leave the
   greeter alone for a moment.
2. Unlock normally.

**Expected:** you return to your own locked session; it is never unlocked by
the switch request itself.

## If something goes wrong

- Nothing happens when the icon is clicked: check that `lock.showSwitchUser`
  is enabled and that you are on the Quickshell lock screen, not hyprlock.
- The greeter does not appear: the shell logs
  `Switch user: SDDM greeter request failed <exitCode>`. Verify that
  `qdbus6 --system org.freedesktop.DisplayManager /org/freedesktop/DisplayManager/Seat0`
  lists the `SwitchToGreeter` method, and that SDDM is running.
- A second session opens on the same VT / the original session disappears:
  check for `ReuseSession=true` and for `DisplayServer=x11-user` overrides;
  `DisplayServer=x11` is the known-good multi-session configuration.
- The original apps are gone: this is not the behavior this feature is meant
  to produce. Report it with `loginctl list-sessions` output from before and
  after the switch.
