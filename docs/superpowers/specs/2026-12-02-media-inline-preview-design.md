# Media inline preview — short design

Date: 2026-12-02

## Intent

In the ii global search Media tab, a highlighted image or video result should
show a small preview of that file inside the option row after roughly one
second, so the user can recognise the file before opening it.

## Goals

- When a Media result row becomes the keyboard-current row and stays there for
  1000 ms, a thumbnail of the image or a poster frame of the video appears in
  the row.
- The preview disappears as soon as the row stops being current.
- Audio results get no preview.
- Existing image/video thumbnail machinery is reused; no new background index
  or process.
- Waffle start menu is unchanged.

## Non-goals

- No preview on hover or on non-media result types.
- No floating preview panel, no playback of video, no Settings toggle.
- No change to result ordering, opening behavior, or the tab strip.

## Constraints

- `ThumbnailImage.qml` already handles image and video thumbnails via the
  freedesktop cache with ffmpeg fallback; use it rather than a new decoder.
- `LauncherSearchResult.qml` has a `category` field defaulting to `type`; add a
  stable `mediaKind` field rather than matching translated type strings.
- Runtime errors were observed in `SearchItem.qml` during visual testing:
  unqualified `itemName` in the clipboard-image `Loader` (lines 205-206) and
  `size: parent.height` in the favicon `Repeater` delegate (line 225). Fix them
  with this change so result rows render reliably.
- No new translatable strings.

## Approaches considered

1. **Inline thumbnail in the highlighted row (chosen).** A `Loader` in
   `SearchItem.qml` becomes active after a 1 s timer while the row is current,
   rendering a `ThumbnailImage` on the right side of the row. Reuses existing
   tokens and decoder; costs a small fixed-width slot in one row.
2. **Floating preview panel near the row.** Larger image and no row-layout
   change, but needs new anchoring and popover lifecycle code.
3. **Thumbnail on every media row.** No timer, but spawns cache lookups and
   ffmpeg generation for every result on every keystroke.

Approach 1 was chosen by the user.

## Decisions

- Add `property string mediaKind: ""` to `LauncherSearchResult.qml`.
- In `LauncherSearch.qml`, the media factories set `rawValue: item.path` and
  `mediaKind: item.kind` in addition to the existing fields.
- In `SearchItem.qml`:
  - a `Timer` with `interval: 1000`, `repeat: false` starts when
    `root.selected && (root.mediaKind === "image" || root.mediaKind === "video")`
    and stops/reset otherwise;
  - a right-side `Loader` is active only after the timer fires, showing
    `ThumbnailImage { sourcePath: root.rawValue; sourceSize: Qt.size(96, 64);
    generateThumbnail: true }` with the surface's existing radius tokens;
  - the preview never changes the row's execution or selection behavior.
- Fix the two delegate errors by qualifying `root.itemName` and replacing the
  favicon's `parent.height` with a stable size derived from the row.
- No visual companion needed: the preview is a single inline thumbnail in an
  existing row.

## Left to the builder

- Exact thumbnail width/height, radius and padding within `Appearance` tokens.
- Whether to keep the "Open" action text next to the preview or hide it while
  the preview is visible (recommended: keep it).
- Test wiring shape: a static test in `tests/` asserting the timer and Loader
  exist, plus the existing hosted and Python suites.

## Approval

Approved by the user with "go" on 2026-12-02.
