# Session restore (hypr-persist)

Hyprland does not remember which apps were open and on which workspace across a
reboot. This feature adds that behaviour with
[hypr-persist](https://aur.archlinux.org/packages/hypr-persist), a small daemon
that snapshots clients via `hyprctl`, stores them as TOML and relaunches them on
their original workspaces at login.

There is **one** session (`last`), like macOS's "reopen windows when logging
back in" — no named profiles.

## What the installer does

`./install.sh` (on Arch, with `yay` available):

1. Installs `hypr-persist` from the AUR. Because `makepkg` refuses to run as
   root, the installer runs `yay` as the target user (`sudo -u "$TARGET_USER"`)
   when it is itself invoked with sudo; if `yay` is missing it bootstraps
   `yay-bin` as that user first. A failure here only warns — it never aborts
   the desktop install.
2. Adds a managed `hl.on("hyprland.start", ...)` block that starts
   `hypr-persist` once per Hyprland session through
   `sessionctl.sh start-daemon` (which stops a stale daemon left over from a
   previous session — e.g. after an SDDM restart — before exec'ing the fresh
   one). The patch is idempotent, and a top-level line from older versions is
   migrated into the start handler so a config reload cannot spawn a second
   daemon. An existing custom invocation (for example one with `--config`) is
   left untouched. The login reconcile is scheduled with a detached
   `sleep 4 && ... sessionctl.sh reconcile`, not `hl.timer`: Hyprland 0.57
   drops Lua timers on a config reload (theme settings/keybind changes during
   login), which silently cancelled the reconcile and left kitty/zen
   un-restored.
3. Seeds `~/.config/hypr/hypr-persist.toml` once if it does not exist. It is
   user-owned after that; reinstalls never overwrite edits.

Steps 2 and 3 are in `scripts/hypr-session-restore/deploy.sh`, shared with
`sync.sh`. A plain `./sync.sh` (not keybinds-only) therefore keeps them in place
after a full re-sync; `--no-session-restore` / `SESSION_RESTORE=0` skips it.
The AUR package itself is only installed by `install.sh` (or manually with
`yay -S hypr-persist`) — syncing alone cannot install packages.

Opt out of the daemon entirely with `./install.sh --no-session-restore` or
`SESSION_RESTORE=0`.

`sync.sh --check` still runs the QML compile gate on demand; the installer runs
that same gate before deploying. The gate was fixed to give generated qmldir
entries versions and to recognise Quickshell's exported QML type names.

## Using it

Open the ii **Session** screen (Super+X by default, or `qs -c end4-pC ipc call
session open`) and use the **Reopen windows at next login** checkbox.

- **Checked** (default): Shutdown, Reboot, Logout and Reboot to firmware
  settings call `hypr-persist save` (unnamed → `last`) while the windows are
  still open, then close them and exit. The next login restores them onto their
  original workspaces.
- **Unchecked**: the flag is written as `restore_on_start = false`, no snapshot
  is taken, and the next login starts with an empty session.
- Sleep and Hibernate do not change the flag or take a snapshot: the session
  stays alive.

The checkbox is the `restore_on_start` key in
`~/.config/hypr/hypr-persist.toml`; writing it preserves every other key in the
file, including keys added by hand.

The daemon also saves periodically (`save_interval`, 60 s by default) and on
exit, so once the explicit pre-exit snapshot is written the helper stops the
daemon (SIGKILL: SIGTERM would make it save). Its periodic or teardown save
can otherwise overwrite the fresh snapshot with a partial session while the
windows are being closed. If the snapshot fails, the daemon is left running as
the fallback.

There is no session-restore control in either bar. The shell still exposes an
IPC target for scripts and keybinds:

```bash
qs -c end4-pC ipc call sessionRestore status
qs -c end4-pC ipc call sessionRestore restoreOnStart
qs -c end4-pC ipc call sessionRestore setRestoreOnStart true
qs -c end4-pC ipc call sessionRestore save
qs -c end4-pC ipc call sessionRestore restore
```

`services/SessionRestore.qml` talks to
`scripts/hypr-session-restore/sessionctl.sh`, which prints one JSON object per
call. It honours `HYPERSIST_BIN`, `HYPERSIST_SESSION_DIR` and `HYPERSIST_CONFIG`
overrides (used by the offline tests). The `list`, `remove` and named
`save`/`restore` IPC forms still work for compatibility, but no UI surfaces
them.

## Configuration notes

- `restore_on_start = true` restores the `last` session at login; the checkbox
  flips it.
- `per_window_launch = true` launches one process per window.
- `restore_layout = false` (seeded) selects the quiet simple restore; see
  below.
- `save_interval` controls how often the daemon writes `last.toml`.
- Add window classes to `[rules] exclude` for transient windows you never want
  to restore (portals, polkit prompts are excluded by default).

Only the keys read by upstream `hypr-persist` matter; an older seeded file may
contain extra keys, and those are ignored by the daemon but preserved by the
helper.

## Workspace and monitor placement

The pre-exit snapshot records both `workspace` and `monitor` for every window.
When the fresh save is written, the shell generates
`~/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua` from it, with
one `hl.workspace_rule({ workspace = ..., monitor = ... })` per saved pair.
`hyprland.lua` loads that file when it exists, so each workspace is already on
its saved monitor before the apps launch. Nothing pins an app to a workspace:
you can still open or move windows anywhere, and the next save records the new
layout.

After `hypr-persist restore`, the shell re-binds workspaces to their saved
monitors (now that windows exist) and silently relaunches any saved window that
did not appear, using `workspace <n> silent`. Focus stealing is suppressed for
that pass. A monitor that is no longer connected is skipped; its workspaces use
Hyprland's default placement rather than an invented monitor name.

Because the daemon restores windows one at a time (waiting up to 15 s for each),
the reconcile pass runs while many apps are launched but not mapped yet. It
therefore never relaunches a window whose app process is already alive (it
scans `/proc`), which is what used to open apps twice right after login. The
terminal sidecar is merged with the snapshot by multiset, so a terminal that is
both in `last.toml` and the sidecar is only counted once.

### Quiet restore

Restore is quiet: apps come up in the background, on their saved workspaces,
without switching to them or taking focus.

- `restore_layout = false` in the seeded config. Upstream's dwindle/master
  reconstruction dispatches `workspace <n>` and `focuswindow` per window while
  rebuilding split trees; the simple restore instead execs each app with
  `[workspace <n> silent]`. Tiled windows arrange themselves in launch order
  on their own workspace, which matches the usual one-app-per-workspace
  layout.
- Reconcile suppresses activation for its pass with
  `hl.config({ misc = { focus_on_activate = false } })` — the legacy
  `hyprctl keyword` form is a no-op ("unknown request") on Hyprland 0.57's
  Lua config — and restores the prior value afterwards. It also remembers
  the workspace that was active when the restore started and returns there
  if anything switched away.
- A window that appears on the wrong workspace anyway (single-instance
  browsers ignore the silent exec rule when launched remotely, landing on
  the running instance's workspace) is moved silently (`follow = false`)
  instead of being relaunched.
- `zen` is excluded from the daemon, like `kitty`: the daemon launched it
  once per saved window and the racing instances duplicated every window.
  Its placement is recorded in the periodic sidecar (fullscreen stripped)
  and reconcile launches it exactly once; zen restores its own tabs and
  windows. `sddm-greeter` is excluded as well — it is not a user-session
  window, and tracked greeter entries otherwise relaunch the greeter at
  login.
- **Do not snapshot mid-restore.** The shell's periodic excluded-apps
  snapshot is skipped while `$XDG_RUNTIME_DIR/end4pc-session-restore-active`
  exists (created by `inhibit-start`, removed by reconcile/restore; stale
  after `SESSIONCTL_RESTORE_MARKER_MAX_AGE`, 10 min). Right after login the
  shell would otherwise overwrite the saved sidecar with the still-partial
  client list before reconcile could relaunch missing apps. `prepare-exit`
  also refreshes the sidecar from the live clients after a clean save, so an
  app closed shortly before logout is not resurrected from a stale snapshot.

## Lock screen during restore

Placement dispatches issued while the session is locked do not stick, so a
restore that runs behind the lock screen loses window/workspace placement —
silently, because the lock screen hides both the failure and the
notification. This applies however the lock was triggered: a manual lock, a
lock at startup, or an idle lock firing straight after login (before any
input, an idle timeout of a few seconds expires while apps are still being
spawned).

Three layers keep restore correct without touching the lock screen itself:

- **Idle inhibitor.** `sessionctl.sh restore`/`reconcile` hold a logind idle
  inhibitor (`end4pc-restore-inhibit`, a transient systemd unit wrapping
  `systemd-inhibit --what=idle`, bounded by `RuntimeMaxSec`) for the duration
  of the restore. The Hyprland start block takes it before the daemon starts,
  so an idle lock cannot fire mid-restore. It is independent of the shell's
  persisted "Keep awake" toggle, and a leaked holder expires on its own.
- **Deferred manual restore.** A `sessionRestore restore` IPC (or shell call)
  made while locked is queued in `services/SessionRestore.qml` and run once,
  immediately after unlock.
- **Waiting, retrying reconcile.** The login reconcile waits (bounded) until
  the session is unlocked — locked state is read from the shell's
  `$XDG_RUNTIME_DIR/end4-pC-locked` marker — then makes up to three passes,
  relaunching each still-missing window only once per invocation so
  slow-starting apps are not duplicated. `misc:focus_on_activate` and the
  idle inhibitor are restored by a trap even if a pass fails.

## Limitations

- Hyprland has no stable full-layout restore API. Floating geometry is
  restored reliably; tiled split trees are reconstructed best-effort from
  saved window positions.
- Browser tabs, scroll positions and unsaved documents are application state:
  they restore only if the application itself persists them.
- If `hypr-persist` is not installed, the checkbox has no effect on saving, but
  the exit still proceeds normally.
- Only the ii Session screen has the checkbox; the Waffle session screen is
  unchanged.

## Tests

```bash
python3 -m unittest tests.test_session_restore_helper tests.test_session_restore_wiring -v
bash tests/test-gen-qs-modules.sh
bash tests/test_qml_compile_check.sh
bash tests/test-lock-user-switch-layout.sh
./tests/qml-compile-check.sh
bash tests/test-session-restore-install.sh
bash tests/integration-session-restore.sh
```

`tests/integration-session-restore.sh` starts a nested Hyprland inside the
current Wayland session, opens two windows on workspaces 2 and 3, saves the
session, exits that compositor, then starts a second instance with no app
autostart entries. The only way both windows can reappear is the saved-session
restore. It needs `Hyprland`, `hyprctl`, `hypr-persist`, `kitty`, `jq`, and a
Wayland session to nest inside; otherwise it exits 77 (skipped).
