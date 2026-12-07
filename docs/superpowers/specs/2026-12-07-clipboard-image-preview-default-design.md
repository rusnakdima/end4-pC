# Design: right-side clipboard image preview by default

## Intent

The clipboard overview on this device shows a right-side card with the actual
image when a clipboard row is hovered. `dmitriy@archpc` instead shows the older
inline thumbnail inside each row. Make the right-side preview the shipped
behavior so new installs and other Hyprland devices get it without copying a
machine-local user override.

## Why

Both hosts run the same shell code and have active `cliphist` watchers. The
only difference is `search.clipboardPreviewPopup`: `true` in this device's
`user-overrides.json`, `false` (the shipped default) on archpc.
`SearchWidget.qml` opens `ClipboardPopover` only when that setting is true;
`SearchItem.qml` shows the inline thumbnail when it is false.

## Goals

- Ship `search.clipboardPreviewPopup: true` so the right-side image card is the
  default on fresh installs and on devices with no explicit override.
- Verify it on archpc after deploy.

## Non-goals / anti-goals

- Do not delete the inline thumbnail path: it remains the explicit opt-out when
  a user turns the setting off.
- Do not copy this device's `user-overrides.json` to other machines.
- Do not change the Hyprland watcher setup: it is already active on both hosts.

## Approach

One-line default change in `defaults/system-config.json`, a test that pins the
default, this design note, then deploy to archpc through `sync.sh` and verify
the effective value and the visible preview.

Alternatives rejected: copying user overrides (one-off, not portable);
removing the inline branch (drops a working opt-out); moving watchers into the
shell (unnecessary — watchers already run on archpc).

## Constraints

- Existing user files with an explicit `false` keep their choice; the layered
  config gives user overrides precedence over system defaults.
- archpc's user file has no key for this setting, so the new default applies
  there once the system config is deployed.
