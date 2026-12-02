# Search tab visual fit — short design

Date: 2026-12-02

## Intent

The six global-search tabs currently overlap when the search field is collapsed
(`LinksCommandFolders` run together), and the tertiary focus border is visually
too strong. Make the tabs fit at any field width and make the active-zone
highlight subtle.

## Goals

- Each tab pill has a fixed minimum width (72 px) with the label centred and
  elided inside `parent.width - 12`; the strip's implicit width is
  `count * 72 + (count - 1) * 6`, so the widget is wide enough for six tabs even
  when the field is collapsed.
- The field keeps its own width behaviour; the widget width is the larger of
  field and tab strip.
- Active-zone border: 1 px, `ColorUtils.transparentize(colTertiary, 0.45)`.
- Selected tab pill: `colTertiaryContainer` background with
  `colOnTertiaryContainer` text, instead of the solid primary pill.

## Non-goals

- No change to tab order, prefixes, categories, focus cycle, or result list.
- No change to Waffle start menu.
- No new settings or translation strings.

## Constraints

- `CategoryTabs.qml` uses a `Repeater` over `tabIds()` with up to six delegates.
- `SearchWidget.qml` owns the three border overlays and uses `Appearance` and
  `ColorUtils` from existing imports.
- Reuse existing tokens; no new colours.

## Approaches considered

1. **Fixed pill widths + subtle tokens (chosen).** Predictable fit, no scrolling
   or font hacks; the widget may be a little wider than a collapsed field.
2. **Smaller font only.** Keeps width but makes labels hard to read and still
   risks overflow with longer translations.
3. **Horizontally scrolling tab strip.** Fits any width but hides tabs and adds
   scroll gesture code.

Approach 1 was chosen.

## Decisions

- In `CategoryTabs.qml`: `Layout.fillWidth: false`,
  `Layout.preferredWidth: 72`, `Layout.alignment: Qt.AlignHCenter` on delegates;
  `implicitWidth: root.tabIds().length * 72 + (root.tabIds().length - 1) * root.spacing`;
  label `width: parent.width - 12`, `horizontalAlignment: Text.AlignHCenter`,
  `elide: Text.ElideRight`.
- In `SearchWidget.qml`: all three zone borders use `border.width: 1` and
  `border.color: ColorUtils.transparentize(Appearance.colors.colTertiary, 0.45)`.
- In `CategoryTabs.qml`: selected pill uses `colTertiaryContainer` /
  `colOnTertiaryContainer`; unselected stays `colSurfaceContainerHigh` /
  `colOnSurfaceVariant`.

## Left to the builder

- Exact 72 px / 6 px values may be tuned by ±4 px after a screenshot check.
- Test shape: static wiring assertions plus the existing suites.

## Approval

Pending.
