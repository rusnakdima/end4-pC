# Global search app context menu — short design

Date: 2026-12-03

## Intent

App results in the ii global search should offer the same right-click actions
the dock already does, plus one new action: open the app directly on a chosen
workspace. The user specifically wants "Pin to dock" and a numbered workspace
row for launching, mirroring the dock's "Move to workspace" row.

## Goals

- Right-click an app result in the global search opens a context menu anchored
  to that row.
- The menu includes desktop-entry actions, "Open new instance",
  "Pin to dock"/"Unpin" and "Open in workspace" with buttons 1–10.
- "Open in workspace N" launches the app silently on workspace N without
  switching the current workspace first.

## Non-goals

- No change to left-click / Enter launching behavior.
- No new menu for non-app results (clipboard, links, commands, folders, media).
- No free-form workspace-number field; the numbered row matches the dock UI.
- No new pinned-app list: reuse `Config.options.dock.pinnedApps` via
  `TaskbarApps`, exactly as the dock menu does.

## Constraints

- Reuse `modules/common/widgets/DockContextMenu.qml`; do not duplicate its menu
  item component.
- `DockContextMenu` currently derives its popup side from `DockStyle.position`.
  Add an explicit anchor-side override so the same component works when hosted
  by the search panel.
- Launch via Hyprland's `hl.dsp.exec_cmd(cmd, { workspace = "<n> silent" })`
  dispatcher (verified in the Hyprland wiki). The command comes from the
  desktop entry; escape it for both QML→Lua and the shell.
- Tests: TDD with hosted shell tests (`SearchItem` right-click wiring) and
  Python wiring checks; keep `tests/functional-coverage.sh` mappings in sync.

## Approaches

1. **Reuse DockContextMenu (chosen).** `SearchItem` exposes its desktop id and
   calls `contextMenu.open(row, appId)` on right-click (`altAction`, the same
   hook dock buttons use). The menu gains an "Open in workspace" row. Least new
   code; one menu to maintain.
2. **Dedicated search menu.** Isolated from dock-specific styles but duplicates
   the menu item component and focus/anchor handling; rejected as unnecessary
   duplication.

## Decisions

- The menu is supplied by `SearchWidget` and passed to each delegate, so a
  single menu instance serves the whole result list.
- The workspace row is always visible for an app with a desktop entry, not only
  when the app already has windows — this is about *launching*, not moving.
- "Pin to dock" keeps the dock's existing list and label logic.
- Right-click uses `RippleButton.altAction`; no new MouseArea is added.

## Left to the builder

- Exact placement of the new row relative to "Open new instance" and pin.
- Whether to close the menu immediately after launching (recommended: yes).
- Translation key naming and escaping details.

## Approval

Approved by the user with "A" on 2026-12-03.
