# Design: per-app rule "Enabled" status

## Intent

Add an on/off status to every rule in **Settings → Layout → App window rules**, so
the user can temporarily suspend one app's behavior without deleting the rule
and turn it back on later with the same switch.

## Why

Today a rule is either in the list and active, or deleted. There is no way to
pause a rule for a while and restore it exactly as it was. The user asked for a
status switch **on each app rule**, flipped manually — no timer, no master
switch — and wants the off state to survive a shell reload.

## Goals

- A saved `enabled: bool` field on each app rule; a rule without the field (an
  older config) is treated as enabled.
- An "Enabled" switch at the top of the expanded rule card. A disabled card
  dims in the collapsed list and shows a "Disabled" badge instead of its mode.
- A disabled rule has no effect: it is skipped by window matching, by the
  generated Hyprland rules file, and by the rule-activity flags.
- Flipping a switch immediately updates windows that are already open, using
  the reconcile path that already clears mode/opacity/pin overrides when a
  rule stops matching.

## Non-goals

- No timer or automatic re-enable.
- No global "suspend all rules" switch and no separate parked-rules list.
- No change to the Super+P keybind, `DesktopUtilities.toggleAlwaysOnTop()`,
  dock pinned launchers, or the tiling/stacking decision logic itself.

## Constraints

- QuickShell / QML 6; reuse `AppWindowRules.qml`, `WindowMode.qml`,
  `WindowControls.qml`, `Config.qml`.
- Only `translations/en_US.json` gains new strings; other locales fall back to
  English, as with the opacity and pin switches.
- Backward compatible with configs that have no `enabled` field.
- Hosted tests `tst_window_mode.qml` and `tst_app_window_rules.qml` cover the
  behavior; `tests/qml-compile-check.sh` and `tests/run-python-tests.sh` guard
  the rest.

## Approaches

1. **Saved `enabled` field per rule (chosen)** — keeps the rule list intact,
   survives restarts, and reuses the existing commit/apply/reconcile path.
2. Move disabled rules into a separate "parked rules" list — clearer visual
   separation, but needs a second list and careful ordering when moving rules
   back, for no behavior the user asked for.
3. Runtime-only suppression — rejected by the user, who wants to control the
   switch themselves across reloads.

## Design decisions

- One predicate, `WindowMode.ruleEnabled(rule)` (`rule?.enabled !== false`), is
  the single source of truth for "is this rule live?". It is applied in
  `matchRule()`, `rulesSource()`, the `hasSpanRules` / `hasOpacityRules` /
  `hasPinRules` flags, and `WindowControls.hasSpanRule()`.
- The settings widget carries `enabled` through `snapshot()`,
  `configSnapshot()`, `loadFromConfig()` and `addEntry()`. New rules start
  enabled; an old rule without the field loads as enabled and the next commit
  writes the explicit value.
- The header shows a dimmed label and a "Disabled" badge while the rule is off,
  so the collapsed list still tells which rules are live.
- A disabled rule is still a rule: editing its fields works while off, and
  changes are saved but have no effect until it is switched back on.
