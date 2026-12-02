# Design: per-app "Always on top" pin rule

## Intent

The user wants to manage Hyprland's window pin (Super+P, the theme's "Always On Top") from **Settings → Layout → App window rules**, per app/window, without forcing the window to ignore global opacity.

## Why

Today the only rule-level pin is a side effect of the PiP marker: `WindowMode.wantsAlwaysOnTop()` reads `rule.disableOpacity`, and `rulesSource()` emits `pin = true` only when `disableOpacity` is true. There is no visible pin control on the App window rules card, so a user who wants a window always on top has to either press Super+P every time (transient) or also force the window fully opaque.

## Goals

- A dedicated `pin: bool` field on an app rule, with a "Pin (Always on top)" switch inside the expanded rule card and a pin indicator on the collapsed header.
- `pin = true` written to `windowMode.lua` for matching windows; already-open windows pinned/unpinned by the reconcile loop. Applies to future windows of the app and survives a shell reload.
- Pin is independent of mode (tiling/stacking/span) and of `disableOpacity`.
- Upgrade safety: a legacy rule with `disableOpacity: true` and no `pin` field keeps its pin. The next edit writes `pin: true` explicitly. An explicit `pin: false` always wins over the legacy fallback.

## Non-goals

- No live list of currently open windows with pin toggles (rejected by the user).
- No change to the Super+P keybind, `DesktopUtilities.toggleAlwaysOnTop()`, or dock pinned launchers.
- No change to float/mode decision logic.

## Constraints

- QuickShell/QML 6; reuse `AppWindowRules.qml`, `WindowMode.qml`, `Config.qml`, `Persistent.qml`.
- Only `translations/en_US.json` gets the new strings; other locales fall back to English (same as the opacity toggle).
- Backward compatible with configs that lack `pin`.
- Hosted shell tests `tst_window_mode.qml` and `tst_app_window_rules.qml` cover behavior; `tests/qml-compile-check.sh` and `tests/run-python-tests.sh` guard the rest.

## Approaches

1. **Dedicated `pin` field (chosen)** — matches the request, decouples pin from opacity, persists.
2. Keep reusing `disableOpacity` — no work, but keeps the coupling the user hit.
3. Live open-window pin list — rejected as transient.

## Builder notes

- Centralize the legacy rule in one `WindowMode.rulePins(rule)` predicate so the rules file, runtime predicate and settings widget agree.
- Title-scoped rules also need the `initial_title` emission for `pin`, mirroring the opacity rule.
- Span rules keep their existing emission; add `pin = true` to it.
- `onWindowOpened()` returns early on some paths, so those paths must also schedule reconcile when a pin rule matches.
