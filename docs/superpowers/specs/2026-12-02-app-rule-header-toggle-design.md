# Design: visible on/off switch on app rule headers

## Intent

Let the user flip an app rule's enabled status directly from its collapsed card
in **Settings → Layout → App window rules**, without expanding the card.

## Why

The saved `enabled` field and its switch already exist, but the switch sits
inside the expanded panel. The user wants the status control visible and
clickable on the collapsed header.

## Goals

- A real `StyledSwitch` in each rule's header row, visible whether the card is
  expanded or collapsed.
- Clicking it writes the same `enabled` field as the existing switch and does
  not expand or collapse the card (the header button remains a sibling, not a
  parent, of the switch).
- The explanatory tooltip moves to the header switch.

## Non-goals

- No change to how a disabled rule affects windows, to persistence, or to the
  legacy default.
- No master switch, no timer, no separate parked list, no icon-only button.

## Constraints

- QuickShell / QML 6; `RippleButton` owns its own `MouseArea`, so a nested
  switch would also trigger the header's expand action. The switch must be a
  sibling in `headerRow`.
- Existing `StyledSwitch`, `StyledToolTip` and `Translation.tr` are reused; the
  two existing tooltips keep their strings, so the translation count stays
  2016.
- Hosted test `tst_app_window_rules.qml` covers the new behavior; targeted QML
  compile check and the other hosted tests guard the rest.

## Approaches

1. **Header switch replaces the expanded-panel switch (chosen)** — one control
   in a fixed place, no duplicate state or clutter.
2. Add the header switch alongside the expanded one — two synchronized
   controls, more clutter, no benefit the user asked for.
3. Compact `toggle_on` / `toggle_off` icon button — smaller, but reads as an
   action rather than an on/off status.

## Design decisions

- Add `objectName: "ruleEnabledSwitch-" + index` to the switch and
  `objectName: "ruleCard-" + index` to the delegate so the hosted test can
  select the exact card it added even when an earlier test left a rule behind.
- The switch uses `onClicked: root.setField(index, "enabled", checked)`;
  `onToggled` would also fire for binding-driven changes.
- Remove the `ConfigSwitch` "Enabled" block from the expanded panel. The
  header switch tooltip carries its explanation string, so no translation key
  is added or removed.
