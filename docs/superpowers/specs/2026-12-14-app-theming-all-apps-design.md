# Design: app-wide theming coverage for every window type

**Status:** draft (for approval) · **Scope:** GTK3, GTK4/libadwaita, Qt5/Qt6 Widgets, Qt Quick/Kirigami, Flatpak and Electron application windows

## Intent and why

The end4-pC shell derives a Material You palette from the wallpaper and follows a light/dark mode. `features/app-theming/` already pushes that mode and palette to external apps, but only GTK3 and part of Qt actually follow it:

- The Remmina context menu (GTK3) renders as pill-on-pill rows: the guarded CSS paints `menuitem` and the popover surface with the same colour while adw-gtk3 keeps its own rounded item backgrounds. There are no separator, hover or disabled rules, and the same block is used for both modes.
- GTK4/libadwaita (Nautilus, pavucontrol, File Roller, …) never see the current palette: matugen writes it to `~/.config/gtk-4.0/colors.css`, but GTK4 only loads `gtk.css`, which is stale from an older wallpaper (orange accent while the current palette is blue).
- Qt5 has a generated qt5ct palette that is never selected; Electron apps, flatpaks and the remaining toolkits have no sink at all.

The user wants every window type to have correct styles in light **and** dark mode, and a per-app analysis of what is covered.

## Evidence (verified on this machine, 2026-12-14)

App inventory from `.desktop` files + linked libraries + `flatpak list`:

| Toolkit | Count | Examples |
|---|---|---|
| GTK3 | ~19 | Thunar, GIMP, Remmina, remote-viewer, xarchiver, nwg-look |
| GTK4/libadwaita | 15 | Nautilus, pavucontrol, File Roller, Loupe, gnome-text-editor, missioncenter |
| Qt6 | 32 | Dolphin, Konsole, OBS, Telegram, EasyEffects, KDE Connect, qBittorrent |
| Qt5 | 2 | qt5ct, openfortigui |
| Electron | several | Discord, GitHub Desktop, CurseForge, Antigravity |
| Flatpak | 3 | Bottles, LibreOffice, Sober |

Deployed-state findings:

- `~/.config/gtk-3.0/gtk.css` - matugen base is fresh, guarded block has the pill bug above.
- `~/.config/gtk-4.0/gtk.css` - stale palette (older wallpaper); `colors.css` is fresh but never imported.
- `~/.config/qt6ct/qt6ct.conf` - Fusion + `Matugen.conf` palette, wired.
- `~/.config/qt5ct/qt5ct.conf` - no colour scheme selected.
- `~/.config/Kvantum/` - `MaterialAdw`, `Colloid`, `matugen` present; active theme `MaterialAdw`.
- `~/.config/hypr/hyprland/env.lua` - `QT_QPA_PLATFORMTHEME=qt6ct`, `QT_QUICK_CONTROLS_*` present.
- Palette source `~/.local/state/quickshell/user/generated/material_colors.scss` carries the full M3 token set (81 lines), but `render_template()` substitutes only 7 tokens.

## Goals

- Every GTK3, GTK4/libadwaita, Qt5/Qt6 Widgets, Qt Quick/Kirigami, Flatpak-packaged and Electron window follows the shell's light/dark mode.
- Where the toolkit allows it, windows also receive the Material You palette (not just the mode).
- GTK3 menus, popovers and dialogs (the Remmina symptom) render as coherent MD3 surfaces in both modes.
- A repeatable per-app coverage audit and a documented matrix (toolkit → mechanism → mode → palette → gap).

## Non-goals / anti-goals

- Theming the *content* of Electron apps (Discord themes, VS Code editor colours). They follow light/dark; their internal theme stays theirs.
- Firefox, LibreOffice, and terminal emulators: they have their own theming systems. They follow the desktop dark/light preference where the toolkit already does; no new sink. (Decision in this doc; can be reopened.)
- Injecting into third-party windows: config and environment only.
- Guaranteeing live reload: some toolkits re-read config only at startup; the matrix says which.

## Constraints

- `scripts/theming/app-theming.sh` stays the single runtime authority; `features/app-theming/manifest.json` stays the declarative contract.
- Guarded CSS blocks only: never overwrite text outside `/* end4-pC MD3 app theming:begin|end */`.
- No new hard dependencies. `flatpak` is used only if present; Electron needs nothing new.
- Every change must work in both modes: colours come from the palette tokens, never hardcoded hex.
- Existing opt-outs (`APP_THEMING*`, `--no-app-theming*`) keep working; new sinks get toggles.

## Approaches considered

1. **Extend the existing sink layer (chosen).** One palette source, per-toolkit sinks, covered by the existing Xvfb render harness. Most work inside this repo, but the only approach that can honestly claim "all apps".
2. **Adopt external theming tools per toolkit** (Gradience for GTK4, pywalfox, Material You extensions). Deeper per-app styling for free, but several competing palette sources, new dependencies, unmaintained tools and much harder verification.
3. **Consistency pass only.** Fix the two visible bugs and document the rest. Cheapest, but "all apps" stays half-true.

## Design

### A. Palette delivery

`render_template()` substitutes any `{{token}}` present in the palette (the loader already stores the whole M3 set), keeping the current seven fallbacks. Templates gain access to `onSurfaceVariant`, `surfaceContainerHigh/Highest/Low`, `outlineVariant`, `primaryContainer`, `onPrimaryContainer`, `errorContainer`, `onError`, `inverseSurface`, etc.

Missing-token policy: every token a template references gets a `TOKEN_FALLBACK` entry, so a fresh host with no palette still renders a usable dark block. If a token is still unresolved, `render_template()` fails with a message naming it and `write_css_block()` leaves the previous block in place rather than writing invalid CSS. Tests render with both a full palette and no palette and assert no literal `{{` and no empty declaration.

### B. GTK3 sink (`gtk3.css.tmpl`)

Rewrite the guarded block as a proper MD3 layer instead of blanket overrides:

- Menu surfaces: `menu`, `.menu`, `.context-menu`, `popover.background`, `popover.menu`, `popover > contents` → `surfaceContainerHigh` background, `onSurface` text, 1px `outlineVariant` border, 12px radius, 6px padding.
- `menuitem`: transparent background, 8px radius, sane min-height/padding; `:hover`/`:selected` → `surfaceContainerHighest` (or primary state layer); `:disabled` → `onSurface` at 38%; `separator` → `outlineVariant`, 1px with margins. This is the Remmina fix and applies to every GTK3 context menu.
- Buttons: outlined non-flat buttons; flat buttons stay transparent with a hover state layer; `suggested-action` uses `primaryContainer`/`onPrimaryContainer`.
- Entries/views: `surfaceContainer` with `outline` border and a `primary` focus ring; selections use `primaryContainer`/`onPrimaryContainer` (better list contrast than `primary`/`onPrimary`).
- Split the block: the base MD3 layer is gated by `appTheming.gtk`; the Thunar-scoped chrome rules move to their own template appended to the same guarded block only when `perApp.thunar` is on. Turning off the Thunar toggle must never remove the menu fix.
- Stop overriding `window.background`/`headerbar` backgrounds globally where adw-gtk3 already provides them; only style what needs it.

### C. GTK4/libadwaita sink (`gtk4.css.tmpl` + `apply_gtk4`)

- Do not rely on `colors.css` being imported: define the full Adw named-colour set (`window_bg_color`, `window_fg_color`, `view_bg_color/fg`, `headerbar_*`, `popover_*`, `card_*`, `dialog_*`, `sidebar_*`, `accent_bg_color/fg/color`, `destructive_*`, `success_*`, `warning_*`, `error_*`, `shade_color`, `scrollbar_outline_color`) from the M3 tokens inside the guarded block. Last definition wins in GTK CSS, so stale content above is neutralised.
- Remove the `window`/`popover`/`menuitem` background overrides that fight libadwaita; add MD3 refinements only where Adw leaves gaps (menu items, entries, selection).
- Migration for `gtk-4.0/gtk.css`: if the file is recognisably matugen-generated only (starts with the matugen header and has no guard), replace it with the guarded block; otherwise append the guard and leave user content.
- `gsettings color-scheme` already drives Adw light/dark; keep it.

### D. Qt Widgets sink (Qt6 + Qt5)

- Qt6: keep the existing three knobs; verify in both modes with the render test (Kvantum light/dark kvconfig, qt6ct `Matugen.conf`, `kdeglobals ColorScheme=Matugen`).
- Qt5: `write_qt5ct_scheme` generates the palette from the same M3 tokens (mirroring `write_qt6ct_scheme`) into `~/.config/qt5ct/colors/matugen.conf`, then selects it in `qt5ct.conf` (`color_scheme_path`, `custom_palette=true`, `style=Fusion`). The repo cannot rely on the user's matugen config shipping a Qt5 template. `QT_QPA_PLATFORMTHEME=qt6ct` serves Qt6 only, so Qt5 palette is best-effort; the matrix documents that a Qt5 app needs `QT_QPA_PLATFORMTHEME=qt5ct`. This is a documented limitation, not a new env hack.

### E. Qt Quick sink

Already implemented (`qtquickcontrols2.conf`, `QT_QUICK_CONTROLS_*` env in `env.lua` and `environment.d`). Add both-mode assertions to the render/unit tests and keep the gated KDE Connect restart.

### F. Flatpak sink (new, toggle `appTheming.flatpak`)

If `flatpak` exists: per-app `flatpak override --user <app-id>` for the GUI flatpaks found by the audit (never a global override), granting read access to `xdg-config/gtk-3.0`, `gtk-4.0`, `Kvantum`, `qt6ct`, `kdeglobals`, `xdg-data/themes`, `xdg-data/color-schemes`, plus the Qt/Quick env variables. Each override file is backed up first; disabling the toggle restores those backups (a bare `--reset` would wipe the user's own overrides). This is what makes Bottles, Sober and the LibreOffice flatpak see the same theme as native apps.

### G. Electron apps (documentation only, no toggle)

Electron follows the GTK dark preference through `color-scheme`, which the GTK sink already sets, and nothing in the repo exports `GTK_THEME`. So there is no honest sink to build: no config key, no new code path. The matrix documents per app that mode follows and the palette does not (e.g. a VS Code-family theme from the existing matugen template is a follow-up, not promised here).

### H. Coverage audit (`scripts/theming/app-coverage.sh`)

Small read-only audit: scans `.desktop` files, classifies executables by linked libraries (GTK3/GTK4/Qt5/Qt6/Electron), adds flatpaks and currently running windows (`hyprctl clients`), and prints a table (or `--json`) joining each app with the sink from `manifest.json`, its mode and palette support, and a gap note. This is the repeatable "analysis all apps"; the matrix document is its checked-in snapshot.

### I. Settings and docs

- New key under `appearance.appTheming`: `flatpak` (default true), surfaced as a toggle in `modules/ii/settings/DashboardSettingsCatalog.qml` following the existing pattern.
- `docs/design/app-theming-matrix.md`: the per-app matrix (this machine's snapshot + the generic catalog).
- `features/app-theming/README.md` updated for the new sinks.

### J. Tests

- `tests/app-theming/test_app_theming.sh` (throwaway `$HOME`): GTK3 block has menu hover/separator rules and no `menuitem` background; the Thunar section is present only with `perApp.thunar`; GTK4 block defines `accent_bg_color` and neutralises stale content; qt5ct scheme is generated and selected; flatpak per-app override invoked and restored on disable (fake `flatpak` in `PATH`); token fallback with an empty palette; idempotency and both modes; no literal `{{` or empty declaration left.
- `tests/app-theming/test_app_theming_render.sh` (Xvfb): add a minimal GTK3 menu harness (pygi is available) - open a context menu, sample pixels: idle rows equal the menu surface, hovered row differs; add a GTK4 Adw harness (pygi available) - sample window/popover colours against the expected tokens; keep the Dolphin Qt test in both modes.
- `tests/app-theming/test_app_coverage.sh`: audit classification against a fake `.desktop`/flatpak set.
- Manual smoke (documented): Electron app follows mode; one flatpak sees the GTK theme.

## Verification

- All app-theming tests pass in both modes; `functional-coverage.sh` clean; `sync.sh --check` clean.
- Manual: open Remmina's context menu in light and dark mode; Nautilus follows the palette; Dolphin unchanged; one flatpak follows; Discord follows mode.

## What is left to the builder

- Confirm the exact Adw named-colour list and M3 role mapping against a running GTK4 app.
- Verify `flatpak override` flag names and the override file location; confirm no sandbox-specific surprises for Bottles/Sober.
- Decide the GTK3 menu pixel assertions' tolerances on the render harness.
- Verify the Qt5 best-effort path on the two installed Qt5 apps.

## Decisions taken during review (2026-12-15)

- Qt5: generate the palette in-repo (do not depend on the user's matugen template) and select it.
- GTK3: the base MD3 block is gated by `appTheming.gtk`; Thunar chrome is a separate template gated by `perApp.thunar`.
- Missing palette token: `TOKEN_FALLBACK` covers every referenced token; an unresolvable token aborts that block's render and keeps the previous CSS.
- Flatpak: per-app overrides only, backed up, restored when the toggle is turned off.
- Electron: documentation only - no toggle, no code path.
