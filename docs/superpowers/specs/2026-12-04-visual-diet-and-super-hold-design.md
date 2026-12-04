# Visual Diet + Super Hold Design

Date: 2026-12-04
Status: approved

## Intent

The shell stutters during UI operations, most visibly when the launcher opens.
The Super-hold workspace HUD (numbers over the app icons, as upstream) was lost
when the old `SUPER_L`/`SUPER_R` binds were replaced by the Lua tap detector.

## Goals

- Move the video wallpaper decode out of the Quickshell process.
- Stop the background ring visualizer and its 60 fps cava stream.
- Restore the upstream Super-hold workspace HUD without breaking tap-Super,
  Super+key combos, or Super+mouse window drag/resize.

## Non-goals

- Do not change the overview's live window previews or its open/close
  animation. That is a follow-up only if the launcher still stutters.
- Do not change the bar, dock, or panel visuals.

## Approaches considered

- **A — keep the look, remove the stalls.** Pause background work while
  overlays are open, preload the overview, make previews static. Keeps the
  animated background but changes overlay behavior.
- **B — visual diet (chosen).** Play the clip through the existing external
  `mpvpaper` supervisor and disable the background ring visualizer. Removes
  the two continuous consumers from the shell process at the cost of moving
  the wallpaper out of the shell's compositing path.
- **C — minimal.** Restore the HUD and touch nothing else. Does not address
  the measured background load.

## Decisions

- `mpvpaper` runs on the existing 2134x1200@30 proxy. A mapped transparent
  `quickshell:background` Bottom layer above it made the QML main thread
  repaint the whole shell at video rate (92-100%); the same shell with the
  external player visible but the shell layer unmapped idles at ~2-3%.
- Final solution: `Background.qml` unmaps its PanelWindow while the external
  player is available (`externalVideoActive`). `mpvpaper` owns the video; the
  shell shows the poster only when the player is unavailable. The desktop
  widgets live in that window and are therefore hidden while the video plays;
  the bar's clock remains.
- The launcher pauses the player while it is open (`LiveWallpaper.uiPaused`)
  and restores the user's own pause state on close. The launcher costs ~28%
  instead of ~100% and the clip resumes when the launcher closes.
- `background.inShellVideo` defaults to `false` in the project and in the live
  user overlay, so fresh installs, re-syncs, and the running session agree.
  The shell-side `false` path is what makes the external player plus poster
  fallback work.
- `background.widgets.visualizer.enable` stays `false` in the project default
  (it already is); the live user overlay is changed from `true` to `false`.
- The Super-hold state is driven from the existing `input.keyboard.key` Lua
  hook, not from `SUPER_L` binds: on the first Super press dispatch
  `quickshell:workspaceNumber`; on release dispatch the new
  `quickshell:workspaceNumberRelease`. This sees combos and does not grab keys.
- `Workspaces.qml` follows `GlobalStates.superDown` regardless of
  `bar.autoHide.showWhenPressingSuper.enable`; that toggle only controls the
  bar auto-hide reveal.
- Holding Super keeps the upstream behavior: numbers appear on every
  workspace, the biggest-window app icons stay visible and shrink.

## Verification

- Offline tests for the keybind hook and the new config defaults.
- Keybind catalog validator, QML compile check, shell tests.
- Manual: hold Super, tap Super, Super+key, Super+drag; launcher with windows;
  wallpaper at rest, lock screen, fullscreen; CPU/GPU before and after.
