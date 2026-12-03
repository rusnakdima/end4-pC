# Search "Open with" default apps — short design

Date: 2026-12-03

## Intent

Every "open" action in the ii global search should use an app the user chose
in this project's Settings. The existing Default apps rows are quick-launch
bind overrides and have no roles for images, video or audio, so search needs
its own five app choices.

## Goals

- Settings → Spotlight offers command fields for Folders, Files, Images,
  Video and Audio under "Open with".
- Folder, file, image, video and audio results in global search open with the
  configured command.
- Clipboard results that point at a path use the same helper.
- An empty field falls back to `xdg-open`; folders fall back to the configured
  File manager role if no Folders command is set.

## Non-goals

- No new roles in the frozen keybind catalog (`apps-*` binds) and no baseline
  blessing.
- Links/browser-history results keep their existing behavior.
- No new file picker UI; commands are entered as text, like prefix fields.

## Constraints

- Config persists through the existing `JsonObject` under `search`.
- Settings text fields must be debounced (500 ms) like the prefix fields, to
  avoid racing the 50 ms config-file reload while typing.
- Commands are shell lines; the path must be passed as a single-quoted,
  escaped argument, never interpolated raw.
- New logic needs hosted shell tests and Python wiring checks.

## Approaches

1. **Project config "Open with" fields (chosen).** Five commands under
   `search.openWith`, used by a single helper in `LauncherSearch`. No catalog
   changes.
2. **Extend the Default apps roles.** Would require new `apps-*` keybind
   entries and a catalog baseline refresh; rejected as disproportionate.
3. **System MIME defaults only.** `xdg-open` already does this, but gives the
   user no project-level control; rejected.

## Decisions

- Media kind mapping: `image → images`, `video → video`, `audio → audio`;
  file-search directories → `folders`, other files → `files`.
- The helper returns a command string so it can be tested without spawning a
  process; execution stays in `LauncherSearch`.
- Folders priority: Folders command, then File manager role, then `xdg-open`.
- Other kinds priority: configured command, then `xdg-open`.

## Left to the builder

- Exact labels and ordering in the Settings section.
- Whether to trim whitespace from configured commands (recommended: yes).
- Translation keys and key-count pin updates.

## Approval

Approved by the user with "i approve, start" on 2026-12-03.
