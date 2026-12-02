# Translucency Scoped to Settings — Design

> Status: approved 2026-12-02.

## Intent and why

The repo-wide semantic-surface migration made sidebar, control-center, popup and dialog blocks see-through. The user wants translucency only in Settings; all non-Settings surfaces must be solid again, while Settings keeps its current appearance exactly.

## Goals

1. Settings surfaces (window, panes, cards, grouped rows, search popup, dialogs reached from Settings) stay translucent as shipped.
2. Every non-Settings surface returns to its pre-migration opaque fill.
3. Shared components used by both sides are scoped explicitly, not by global state.

## Non-goals

- Changing any `Appearance` token used by Settings (`colSurface*`, `colLayer*`, `contentTransparency`).
- Rewriting Settings pages or changing Settings layout/behaviour.
- Touching other workers' uncommitted files.

## Constraints

- Repo `/mnt/Other/THEMES/end4-pC`, branch `main`; commits get pushed to `origin/main`.
- Do not run `sync.sh`; deploy only if the human partner asks for a live reload.
- Hosted QML tests need `XDG_CURRENT_DESKTOP=Hyprland` and `XDG_SESSION_DESKTOP=hyprland`.
- Known pre-existing failures stay reported, not fixed: full `qml-compile-check.sh` (5 unresolved-type diagnostics), `test_preview_size.sh` compile step, `tst_unified_settings.qml` content-y assertion, 45 functional-coverage unmapped areas.

## Approach (A — chosen)

1. Restore `colUiPopupBackground` to `Config?.options.appearance.uiBackground === "oled" ? "#000000" : colLayer1Base`. Settings does not use that token (its search popup uses `colSurfacePopup` directly), so this fixes all legacy popup callers at once.
2. Restore each directly-migrated non-Settings surface to its exact pre-migration token (verified from commit `830194b`).
3. `Toolbar.qml:19`: default `colBackground` back to `Appearance.m3colors.m3surfaceContainer`; the sole Settings caller `DashboardContent.qml:347` sets `colBackground: Appearance.colors.colSurfacePane` explicitly.
4. `GroupedList.qml:10`: keep the translucent `colSurfaceCard` default for ~100 Settings callers; the 5 non-Settings callers (`NightLightDialog` ×4, `NetworkSpeedPopup` ×1) set `bgcolor: Appearance.colors.colLayer1Base` explicitly.
5. Invert static tests that required semantic tokens outside Settings; keep Settings token tests; scope the no-opaque global guard to Settings surfaces only.

## Alternatives rejected

- Separate Settings wrapper components: ~100 files touched for the same visual result.
- New opaque token family: extra tokens and churn with no benefit.

## Acceptance checks

- `python3 -m unittest discover -s tests -p 'test_*.py'` green.
- Hosted `tst_unified_settings.qml` and `tst_surface_tokens.qml`: no new failures.
- Targeted `qml-compile-check.sh` on changed QML; functional-coverage count unchanged.
- Visual check by the human partner: Settings unchanged; sidebar/control-center/popup blocks solid.
