# Semantic Surface Tokens — Design

> Status: approved 2026-12-02. Implemented per plan `2026-12-02-semantic-surface-tokens.md` (plan pruned after completion).

## Intent and why

Settings and several other shell surfaces hardcode opaque fills (`colLayer*Base`, raw `m3colors.m3surface*`, `colUiPopupBackground`), so enabling end4-pC's transparency settings has no effect there. The user wants every UI element to follow the theme's opacity/translucency rules. A named surface vocabulary in `Appearance.qml`, derived from the existing transparency values, makes that consistent and prevents future surfaces from silently opting out.

## Goals

1. Every UI surface follows the configured transparency: solid with transparency effectively off, translucent when on, including Automatic mode.
2. No call site decides opacity by choosing a `*Base` or raw M3 token.
3. Tests that currently enforce opacity are inverted; a guard prevents regression.

## Non-goals

- New transparency values or algorithms — we consume the existing `backgroundTransparency` / `contentTransparency`.
- Changing icons, glyphs, gradient stops, or `solveOverlayColor` inputs (they legitimately need opaque colors).
- Hardcoded-hex cleanup unrelated to surface roles.

## Constraints

- Repo `/mnt/Other/THEMES/end4-pC`, branch `main`.
- Do not touch unrelated user edits in `install.sh`, `sync.sh`, `scripts/sddm/`, or SDDM tests.
- Deploy by targeted copy plus `qs -c end4-pC ipc call wallpapers reloadShell`; do not run the user-modified `sync.sh`.
- Hosted QML tests require `XDG_CURRENT_DESKTOP=Hyprland` and `XDG_SESSION_DESKTOP=hyprland`.
- Pre-existing unrelated `tst_translation.qml` failure stays reported, not fixed.
- All colors come from `Appearance` tokens; no new hex values.

## Approaches considered

- **A. Direct token swap + inverted guard tests.** Smallest diff, but every call site repeats the layer-number decision.
- **B. New semantic surface tokens (chosen).** Add `colSurfaceWindow/Pane/Card/Popup/Dialog` aliases derived from the `colLayer*` ladder, then migrate call sites. Single vocabulary for surface roles; future changes to "what a popup is made of" are one line. More files touched, but no new visual math.
- **C. Global override in `ColorUtils`/`Appearance`.** Rejected: `solveOverlayColor` and gradient/icon uses legitimately need opaque inputs.

## Decisions and how it works

New tokens in `Appearance.colors`:

| Token | Derives from | Role |
|---|---|---|
| `colSurfaceWindow` | `colUiBackground` | window/root surface |
| `colSurfacePane` / `colSurfacePaneHover` | `colLayer1` / `colLayer1Hover` | nav rail, toolbar, structural pane |
| `colSurfaceCard` / `colSurfaceCardHover` | `colLayer2` / `colLayer2Hover` | cards, grouped rows |
| `colSurfacePopup` / `colSurfacePopupHover` | `colLayer3` / `colLayer3Hover` | popups, menus, combos, search results |
| `colSurfaceDialog` / `colSurfaceDialogHover` | `colLayer4` / `colLayer4Hover` | dialogs, highest elevation |

`colUiPopupBackground` becomes a translucent alias of `colSurfacePopup`, keeping its name for existing callers and tests.

Transparency-off stays visually solid: an opaque window composites the alpha into a solid blended color. Under Automatic (`contentTransparency` 0.9) cards sit at ~0.1 alpha — the user explicitly chose full rule fidelity over the prior readability override.

## What is left to the builder

Exact per-file token choice where a fill could reasonably be two roles (e.g. a menu vs a card), resolved by the role table above; the plan pins each file.

## Acceptance checks

- `bash tests/qml-compile-check.sh` passes on all changed QML.
- Hosted suite with Hyprland env vars: only the pre-existing `tst_translation.qml` failure remains.
- `python3 -m unittest discover -s tests -p 'test_*.py'` stays green.
- `tests/functional-coverage.sh`: no new unmapped areas.
- Visual check: Settings with transparency off / on / Automatic, plus a popup and a dialog.
