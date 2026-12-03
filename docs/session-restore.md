# Session restore (hypr-persist)

Hyprland does not remember which apps were open and on which workspace across a
reboot. This feature adds that behaviour with
[hypr-persist](https://aur.archlinux.org/packages/hypr-persist), a small daemon
that snapshots clients via `hyprctl`, stores them as TOML and relaunches them on
their original workspaces at login.

## What the installer does

`./install.sh` (on Arch, with `yay` available):

1. Installs `hypr-persist` from the AUR. Because `makepkg` refuses to run as
   root, the installer runs `yay` as the target user (`sudo -u "$TARGET_USER"`)
   when it is itself invoked with sudo; if `yay` is missing it bootstraps
   `yay-bin` as that user first. A failure here only warns — it never aborts
   the desktop install.
2. Adds a managed `hl.on("hyprland.start", ...)` block that starts
   `hypr-persist` once per Hyprland session. The patch is idempotent, and a
   top-level line from older versions is migrated into the start handler so a
   config reload cannot spawn a second daemon. An existing custom invocation
   (for example one with `--config`) is left untouched.
3. Seeds `~/.config/hypr/hypr-persist.toml` once if it does not exist. It is
   user-owned after that; reinstalls never overwrite edits.

Steps 2 and 3 are in `scripts/hypr-session-restore/deploy.sh`, shared with
`sync.sh`. A plain `./sync.sh` (not keybinds-only) therefore keeps them in place
after a full re-sync; `--no-session-restore` / `SESSION_RESTORE=0` skips it.
The AUR package itself is only installed by `install.sh` (or manually with
`yay -S hypr-persist`) — syncing alone cannot install packages.

Opt out with `./install.sh --no-session-restore` or `SESSION_RESTORE=0`.

## Using it

The bar button is enabled by default in both panel families: the ii utility
button group and the Waffle system bar (next to the keyboard/power buttons).
It can be hidden under **Settings → Tools → Utility buttons → Session
restore**. The ii menu can save, restore and delete named sessions; the Waffle
menu offers save and restore (delete is available through IPC).

The shell also exposes an IPC target:

```bash
qs -c end4-pC ipc call sessionRestore status
qs -c end4-pC ipc call sessionRestore list
qs -c end4-pC ipc call sessionRestore save work
qs -c end4-pC ipc call sessionRestore restore work
qs -c end4-pC ipc call sessionRestore remove work
```

`services/SessionRestore.qml` talks to
`scripts/hypr-session-restore/sessionctl.sh`, which prints one JSON object per
call. It honours `HYPERSIST_BIN` and `HYPERSIST_SESSION_DIR` overrides (used by
the offline tests).

## Configuration notes

- `restore_on_start = true` restores the `last` session saved by the daemon at
  login.
- `per_window_launch = true` launches one process per window.
- `save_interval` controls how often the daemon writes `last.toml`.
- Add window classes to `[rules] exclude` for transient windows you never want
  to restore (portals, polkit prompts are excluded by default).

Only the keys in `defaults/hypr/hypr-persist.toml` are read by upstream
`hypr-persist`; an older seeded file may contain extra keys, and those are
ignored.

## Limitations

- Hyprland has no stable full-layout restore API. Floating geometry is
  restored reliably; tiled split trees are reconstructed best-effort from
  saved window positions.
- Browser tabs, scroll positions and unsaved documents are application state:
  they restore only if the application itself persists them.
- The bar button shows an "install hypr-persist" hint while the AUR package is
  missing; the rest of the shell keeps working normally.

## Tests

```bash
python3 -m unittest tests.test_session_restore_helper tests.test_session_restore_patch \
    tests.test_session_restore_wiring -v
bash tests/test-session-restore-install.sh
bash tests/integration-session-restore.sh
```

`tests/integration-session-restore.sh` starts a nested Hyprland inside the
current Wayland session, opens two windows on workspaces 2 and 3, saves the
session, exits that compositor, then starts a second instance with no app
autostart entries. The only way both windows can reappear is the saved-session
restore. It needs `Hyprland`, `hyprctl`, `hypr-persist`, `kitty`, `jq`, and a
Wayland session to nest inside; otherwise it exits 77 (skipped).
