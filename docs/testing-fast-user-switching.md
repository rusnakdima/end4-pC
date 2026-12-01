# Testing fast user switching

The themed lock screen shows a compact user picker above the password field,
modelled on the ii SDDM theme's `UserButton`: a pill with your avatar and name.
Clicking it opens a dropdown of accounts. Picking a user either activates their
existing session or asks SDDM for its greeter, so you can log in as that user.
Your locked session is never unlocked and its apps keep running. A **Switch
user** button (`switch_account`) in the right toolbar toggles the same dropdown.

## Before you start

- SDDM must be running (`systemctl status sddm`). No SDDM restart or config
  change is needed.
- Check `ReuseSession` in `/etc/sddm.conf` or `/etc/sddm.conf.d/*.conf`: it must
  not be `true`.
- This is the **Quickshell** lock screen. With `lock.useHyprlock` enabled the
  themed lock screen (and this picker) is not used.
- The picker can be hidden with **Settings → Dock & Lock → Lock screen → Show
  Switch user button** (`lock.showSwitchUser`, default `true`).
- Accounts are listed following SDDM's own rules (`MinimumUid`, `MaximumUid`,
  `HideUsers`, `HideShells`) and the same file precedence SDDM uses. If your
  account is hidden by those rules, enable **Settings → Dock & Lock → Lock
  screen → Show all accounts** (`lock.showAllAccounts`) to list every account
  from `getent passwd`, including accounts with a `nologin` shell or a UID
  outside SDDM's range.
- The installer moves stale `*.bak*` / `*.old` / `*.orig` files out of
  `/etc/sddm.conf.d` into `/etc/sddm.conf.d/disabled/`, because SDDM reads every
  regular file in that directory, not just `*.conf`.

## Test 1 — view the user list

1. Lock the screen (Super+L, or the lock icon in the bar).
2. Click the user pill above the password field (or the `switch_account` icon in
   the right toolbar). The dropdown refreshes every 5 seconds while open and
   shows:
   - accounts allowed by SDDM's rules, or all accounts if **Show all accounts**
     is enabled;
   - existing seat0 sessions, labelled with their TTY and
     **Return to this session**;
   - **Other user…**, which always opens the SDDM greeter.
3. Click your own row to close the dropdown and focus the password field, or
   press Escape / click outside to close it.

**Expected:** opening the list does not unlock the session, and your apps are
untouched.

## Test 2 — switch to another user

1. Open the user dropdown and choose a user other than your own, or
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

- **No user picker appears:** check `lock.showSwitchUser` and that you are on the
  Quickshell lock screen, not hyprlock.
- **A user is missing:** check SDDM's `MinimumUid`/`MaximumUid`/`HideUsers`/
  `HideShells` in `/etc/sddm.conf.d/*.conf`, then enable **Show all accounts**.
- **The list is empty apart from Other user…:** only your own account exists on
  the machine, or `getent passwd` has no other accounts.
- **A row reports an error:** the list shows the command's message in red.
  For an existing session, activation falls back to the greeter automatically.
- **Greeter does not appear:** check SDDM is active and that
  `dbus-send --system --dest=org.freedesktop.DisplayManager
  /org/freedesktop/DisplayManager/Seat0
  org.freedesktop.DisplayManager.Seat.SwitchToGreeter` succeeds from a terminal.
- **The original apps are gone:** that is not the intended behavior. Report it
  with `loginctl list-sessions` output from before and after the switch.

- **AD/Kerberos accounts:** SDDM hides SID-mapped accounts by default. Use
  **Other user…** to log into an allowed AD account; the lock screen’s
  **Show all accounts** option lists them as well.

- **Live account detection:** the installer enables
  `end4pc-sddm-users.path`, which restarts SDDM only when no user session is
  active. New accounts then appear without logging anyone out.
