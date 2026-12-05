# Session restore: remember workspace and monitor (2026-12-05)

## Intent

After Logout, Shutdown, Reboot or Reboot to firmware settings, the next login must
put each saved app back on the workspace **and monitor** it was on before exit, and
must actually relaunch every saved app. The user stays free to open or move apps to
any workspace manually — nothing in the config may pin an app to a place; only the
layout observed at exit is remembered.

## Why

`last.toml` already records `workspace` and `monitor` per window, and
`Session.qml` already takes a fresh snapshot through `prepareExit()` before closing
windows. hypr-persist 0.1.2 calls `moveworkspacetomonitor` once, at restore start,
before the apps exist. Empty workspaces do not keep that binding reliably, so
windows land on whichever monitor was current at launch time (e.g. saved
workspaces 1–4 on `eDP-1` come back 1–2 on `eDP-1` and 3–4 on `DP-2`). Some windows
also fail to appear because launch/matching races are not retried.

## Goals

- Workspace and monitor from the pre-exit snapshot are reproduced on next login.
- Every saved window is relaunched, including ones the first pass missed.
- Launch and correction happen without workspace flashing or focus stealing.
- The snapshot stays fresh: taken while apps are still open, on every exit path.

## Non-goals / anti-goals

- No app→workspace window rules; no fixed per-app placement.
- No fork of hypr-persist and no changes to its saved TOML schema.
- Do not make workspaces permanently persistent if that would change manual use.
- No changes to Suspend/Hibernate (the live session stays alive).

## Constraints

- `hypr-persist` 0.1.2 owns save/restore and the `last.toml` schema.
- `scripts/hypr-session-restore/sessionctl.sh` is the only shell↔daemon bridge;
  `services/SessionRestore.qml` and the IPC surface must keep working unchanged.
- Official Hyprland docs confirm `hl.workspace_rule({ workspace, monitor })`
  binds a workspace to a monitor, `moveworkspacetomonitor <ws> <monitor>` moves an
  existing workspace, and `hl.exec_cmd(cmd, { workspace = "<ws> silent" })`/
  `dispatch exec [workspace <ws> silent] <cmd>` launch without workspace flicker.
- A saved monitor may be disconnected at the next login; fall back to Hyprland's
  default placement for that workspace, do not invent a monitor name.

## Approaches considered

- **A — pin workspace→monitor from the fresh snapshot, then reconcile (chosen).**
  Generate Hyprland workspace rules from `last.toml` at exit so the monitor binding
  exists before apps launch; after restore, re-bind and relaunch missing windows
  silently. Keeps all logic in this repo, needs no upstream fork, and satisfies all
  four goals. Cost: one generated config file and a small helper change.
- **B — reconcile only after restore.** Fewer moving parts, but windows visibly
  appear on the wrong monitor before being moved — not silent.
- **C — fork/patch hypr-persist in Rust.** Fixes the source but requires building
  and maintaining a forked binary and changing the install path.

## Design

1. **Fresh save stays the source of truth.** `Session.qml` keeps calling
   `prepareExit()` on all four exit paths; `sessionctl.sh prepare-exit` writes the
   `restore_on_start` flag and runs `hypr-persist save` while windows are open.
2. **Generated workspace bindings.** In `prepare-exit` (and after a manual
   `save`), derive one `hl.workspace_rule({ workspace = "<ws>", monitor = "<mon>" })`
   per distinct `(workspace, monitor)` in the fresh snapshot. Write it into a
   managed block in `~/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua`.
   Only include monitors Hyprland currently reports as connected. Preserve any
   user-authored text outside the managed block; the file is regenerated, never
   appended to.
3. **Post-restore reconciliation.** `sessionctl.sh restore` waits for upstream
   restore, then (a) re-issues `moveworkspacetomonitor <ws> <mon>` for the saved
   pairs that have live windows, and (b) compares saved windows with live clients
   by class + workspace; for each missing window it relaunches `launch_cmd` with
   `workspace <ws> silent`. Temporarily disable `misc:focus_on_activate` around
   this pass, as upstream restore does, so nothing steals focus.
4. **Generated file deploy.** The deploy helper `scripts/hyprland/patch-session-restore.py`
   / `deploy.sh` seeds an empty managed block and keeps it idempotent across
   `sync.sh` and reinstalls; `--no-session-restore` continues to skip all of it.
5. **Tests.** Offline unit tests with a fake `hyprctl`/`hypr-persist` cover:
   generating rules from a snapshot, skipping disconnected monitors, idempotent
   regeneration, re-binding, relaunching missing apps, and silent launch. The
   existing integration test should still pass. Live check: save from the real
   desktop, reboot, confirm every window is back on its saved workspace and
   monitor; move apps manually, repeat, confirm the new layout is remembered.

## Decisions made during implementation

- No `persistent = true`: the generated rules bind a workspace to a monitor
  with `hl.workspace_rule({ workspace, monitor })`; Hyprland applies the binding
  when the workspace is (re)created, and an always-alive workspace would change
  manual use. The live reboot check remains the test for this choice.
- No retry loop: reconciliation dispatches each missing window once, then
  returns. All dispatches are best-effort and `misc:focus_on_activate` is
  restored even when one fails, so exit/login are never blocked.
- hyprctl is optional: if it cannot be queried, rule generation and
  reconciliation are skipped and the command still reports success.

