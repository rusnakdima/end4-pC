# Native screenshot annotation editor — design

## Intent

Ryoku's screenshot flow lets you draw on a snip before sharing it. In end4-pC the
same step exists, but it hands the image to an external app: the region
selector's **Edit** action pipes the crop into `satty` or `swappy`
(`modules/common/utils/ScreenshotAction.qml:61`, controlled by
`regionSelector.annotation.useSatty`, default `false`, no Settings UI).

The user wants the pen-with-any-color experience *inside* the shell, GIMP-like
but scoped to screenshots, and explicitly chose a native QML editor over
wiring up Satty better. The shell must keep working without any external
annotation tool.

## Goals

- After a region snip with **Edit** (also right-click on Copy, which already
  switches to Edit), open an in-shell editor on the snip's monitor with the
  selected region at native resolution.
- Freehand **pen** with arbitrary color (HSV picker, hex field, theme palette,
  recent colors) and adjustable size.
- Additional MVP tools: highlighter, eraser, line, arrow, rectangle, ellipse.
- Undo / redo / clear.
- Copy the result to the clipboard as PNG, save it to disk, or close without
  keeping it.
- Keyboard-driven and themed from `Appearance` tokens only.
- Fully offline, no external annotation app required.
- The old Satty/Swappy path stays selectable, not removed.

## Non-goals

- No layers, filters, transforms, or GIMP parity. This is an annotation step.
- No pixel-level eraser in the MVP; the eraser removes whole strokes.
- No pressure-sensitive stroke width in the MVP (possible follow-up: pen
  tablets expose pressure through `MouseEvent`).
- No video recording changes; the record path is untouched.
- No new privileged/system components.

## Constraints

- Quickshell/QML shell; the region selector is a `PanelWindow` with
  `WlrLayershell` overlay and `WlrKeyboardFocus.OnDemand`
  (`modules/ii/regionSelector/RegionSelection.qml:19-37`).
- Screenshots are captured per monitor by `grim -o <screen>` at physical
  resolution (`modules/common/utils/TempScreenshotProcess.qml:12-13`). The
  selector passes region coordinates multiplied by `monitorScale` to the crop
  command (`RegionSelection.snip()`), so the editor must use the same
  conversion.
- Colors, radius, typography come from `Appearance`; config defaults live in
  `modules/common/Config.qml`; Settings entries in
  `modules/ii/settings/DashboardSettingsCatalog.qml`.
- Tests: `tests/qml-compile-check.sh` must pass, plus shell logic tests in
  `tests/shell-tests/`.

## Approaches considered

- **A. Tune the Satty/Swappy path** (small): flip the default, start with the
  pen tool, theme Satty's palette. Fast, but the editor stays a foreign app
  and cannot follow the shell's look.
- **B. Hybrid** (medium): A plus palette generation from the shell colors and
  tool/size presets. Still an external window.
- **C. Native QML annotation editor** (large, **chosen**): build the editor
  into the shell. Full control, fully themed, no dependency, but it is a real
  editor project.

## Architecture

```
RegionSelection.snip() ── Edit ──► ScreenshotEditor.openFromSnip(...)
                                        │
                          ┌─────────────┴─────────────┐
                          │ ScreenshotEditor (service) │  state, strokes,
                          │  undo/redo, export, IPC    │  clipboard, save
                          └─────────────┬─────────────┘
                                        │
                    ScreenshotEditorOverlay (PanelWindow)
                          │
              ┌───────────┼─────────────┐
              │           │             │
      AnnotationToolbar  AnnotationCanvas  ColorPickerPopup
                              │
                       AnnotationStroke (Shape/PathPolyline)
```

### Components

1. **`services/ScreenshotEditor.qml`** (new singleton)
   - State: `open`, `sourcePath`, `sourceScreen`, `cropRect {x,y,w,h}`,
     `strokes` (JS array of stroke objects), `undoStack`, `redoStack`,
     `tool`, `color`, `size`, `dirty`.
   - API: `openFromSnip({path, x, y, width, height, screen})`,
     `openPath(path)`, `addStroke(stroke)`, `undo()`, `redo()`, `clear()`,
     `exportImage()` (returns a grab result), `copyToClipboard()`,
     `saveToFile()`, `close()`.
   - `IpcHandler` target `screenshotEditor`: `open`, `openPath`, `addStroke`
     (JSON, documented scripting API), `close`, `exportTo <path>` (used by
     the render test).
   - **Single session (call):** one editor at a time. `openFromSnip` /
     `openPath` while the editor is open replaces the session only after
     confirming when `dirty`; otherwise it replaces silently. The source
     screenshot is copied to a private snapshot
     (`${Directories.screenshotTemp}/annotation-<epoch>.png`) on open,
     because `image-<screen>` is shared and overwritten by the next snip.
     The snapshot is deleted on close or after export.
   - Owns the export pipeline: `grabToImage` → `saveToFile(tmp)` →
     `wl-copy --type image/png` via `Qt.createQmlObject`-free `Process` or
     `Quickshell.execDetached`, and optional save into
     `Config.options.screenSnip.savePath` / `~/Pictures`.

2. **`modules/ii/screenshotEditor/ScreenshotEditorOverlay.qml`** (new)
   `PanelWindow` mirroring the region selector's overlay setup: transparent,
   `WlrLayershell.layer: Overlay`, `keyboardFocus: OnDemand`,
   `exclusionMode: Ignore`, anchored to `sourceScreen`. Dimmed backdrop
   (`ColorUtils.transparentize("#000000", 0.4)` like the selector), a centered
   card with toolbar + canvas, `Keys` handling for shortcuts. Clicking the
   backdrop asks before discarding a dirty canvas.

3. **`modules/ii/screenshotEditor/AnnotationCanvas.qml`** (new)
   - An `Item` sized to the *native* crop (source image coordinates).
   - Source image: `Image { source: sourcePath; sourceClipRect: cropRect }`
     so no temp crop file is needed. (If `sourceClipRect` proves unreliable
     with Quickshell's image providers, fall back to a `magick -crop` temp
     file produced by a `Process`.)
   - A `Repeater` of `AnnotationStroke` over the stroke model, plus the live
     stroke being drawn.
   - A `MouseArea` covering the canvas maps view coordinates with
     `mapToItem(canvas, x, y)` and emits point streams; the visible canvas is
     wrapped in a scaled container (`viewScale = min(1, availableW/imgW,
     availableH/imgH)`) so export is always native resolution.

4. **`modules/ii/screenshotEditor/AnnotationStroke.qml`** (new)
   One stroke: `Shape { ShapePath { strokeColor; strokeWidth; capStyle:
   ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathPolyline { path } } }`
   for freehand; `PathLine` for line/arrow; `PathRectangle`/`PathAngleArc`
   for shapes; a `Text` item for text. Highlighter = same shape with opacity
   ~0.4 and a wider stroke.

5. **`modules/ii/screenshotEditor/AnnotationToolbar.qml`** (new)
   Tool buttons (Material Symbols), size control, color swatch (opens the
   picker), undo/redo/clear, copy/save/close. Styled with the existing
   `IconToolbarButton`/`Toolbar` widgets used by `OptionsToolbar.qml`.

6. **`modules/ii/screenshotEditor/ColorPickerPopup.qml`** (new)
   SV square + hue strip (Canvas gradients), hex field, palette swatches from
   `Appearance` colors, recent colors. Emits the chosen color.

### Integration

- `RegionSelection.snip()` and `WRegionSelectionPanel.qml` (waffle, its snip
  call site around lines 163-164): when the resolved action is `Edit` and the
  effective backend is `native`, call
  `ScreenshotEditor.openFromSnip({ path: screenshotPath, x: regionX*monitorScale,
  y: regionY*monitorScale, width: regionWidth*monitorScale,
  height: regionHeight*monitorScale, screen: root.screen })`, then dismiss the
  selector. Otherwise keep the existing external command. Both families get the
  feature (call): the waffle family already shares II overlays, so the same
  overlay instance serves both.
- `modules/common/utils/ScreenshotAction.qml`: replace the boolean
  `useSatty` with a string `backend` (`native` | `satty` | `swappy`), default
  `native`. **Migration (call):** because the defaults merge makes `backend`
  always present, resolve at read time in one helper:
  `effectiveBackend() = backend !== "native" ? backend : (useSatty ? "satty" : "native")`.
  Existing Satty users stay on Satty; everyone else moves to the native
  editor. Changing the backend in Settings writes `backend` and clears
  `useSatty`, so the stored value matches the UI.
- `panelFamilies/IllogicalImpulseFamily.qml` and
  `panelFamilies/WaffleFamily.qml`: add
  `PanelLoader { component: ScreenshotEditorOverlay {} }` next to the region
  selector / screen snip.
- `GlobalStates.qml`: add `screenshotEditorOpen` following the existing
  pattern.
- Settings: Tools page section for backend, default tool, brush size; add
  entries to `DashboardSettingsCatalog.qml`.

### Stroke model

```
{
  tool: "pen" | "highlighter" | "eraser" | "line" | "arrow" | "rect" | "ellipse" | "text",
  color: "#rrggbb",
  width: 4,
  opacity: 1.0,
  points: [{x, y}, ...],      // image coordinates, freehand/eraser
  start: {x, y}, end: {x, y},  // line/arrow/rect/ellipse
  text: ""                    // text tool
}
```

Undo/redo stores commands (`add`, `remove`, `clear`) rather than whole arrays.
History is capped (default 200 operations).

### Input and shortcuts

- `MouseArea` (left button): press starts a stroke, move appends points with
  a minimum distance (2 px) to bound the point count, release finalizes.
- Eraser: hit-test stroke segments against the eraser path (distance ≤
  `width/2`) and remove the whole stroke.
- `Keys`: `Esc` cancel/close, `Ctrl+Z` undo, `Ctrl+Shift+Z`/`Ctrl+Y` redo,
  `Ctrl+C` copy, `Ctrl+S` save, `[`/`]` size, `P` pen, `H` highlighter,
  `E` eraser, `L` line, `A` arrow, `R` rect, `O` ellipse.

### Export

1. `AnnotationCanvas.grabToImage(callback)` at native size.
2. `callback.saveToFile(tmpPng)`; on `ready`, copy with
   `wl-copy --type image/png < tmpPng` (bash via `Quickshell.execDetached`),
   then optionally save to the configured directory and delete the temp file.
3. Feedback via the existing notification/OSD pattern; close on success.

### Risks and early spikes

- **`grabToImage` with `Shape` items**: if the grab comes back blank, fall back
  to replaying strokes onto a `Canvas` for export only (display stays Shape).
  Spike this first, before building the toolbar.
- **`Image.sourceClipRect` under Quickshell**: if unsupported, crop with
  `magick` into a temp file (the existing crop command already proves the
  coordinates).
- **HiDPI mapping**: use `monitorScale` exactly as `snip()` does; verify on a
  scaled monitor.
- **Keyboard focus** in a layer-shell overlay: copy the region selector's
  `OnDemand` setup and `Keys` pattern.

## Verification

- `tests/qml-compile-check.sh` PASS on every new/changed QML file.
- `tests/shell-tests/tst_screenshot_editor.qml` (new, registered in
  `tests/shell-tests/shell.qml`): point simplification, undo/redo stack,
  HSV↔hex conversion, crop math with scale.
- Render check `tests/test_screenshot_editor_render.sh` (new): open a fixture
  image via IPC (`openPath`), inject two known strokes via the `addStroke` IPC,
  `exportTo` a PNG, then assert with ImageMagick that the output size equals the
  crop and that the pixel at a stroke point matches the chosen color.
- `tests/functional-coverage.sh`: no new unmapped areas.
- Manual checklist: snip → Edit → draw → copy → paste elsewhere; save file;
  multi-monitor snip; Satty/Swappy backends still work.

## File inventory

| File | Change |
|---|---|
| `services/ScreenshotEditor.qml` | new — state, undo/redo, export, IPC |
| `modules/ii/screenshotEditor/ScreenshotEditorOverlay.qml` | new — overlay window |
| `modules/ii/screenshotEditor/AnnotationCanvas.qml` | new — image + strokes + input |
| `modules/ii/screenshotEditor/AnnotationStroke.qml` | new — one stroke renderer |
| `modules/ii/screenshotEditor/AnnotationToolbar.qml` | new — tools and actions |
| `modules/ii/screenshotEditor/ColorPickerPopup.qml` | new — HSV/hex/palette picker |
| `modules/common/Config.qml` | modify — `screenshotEditor.*`, annotation backend |
| `modules/common/utils/ScreenshotAction.qml` | modify — backend selection |
| `modules/ii/regionSelector/RegionSelection.qml` | modify — Edit opens the editor |
| `modules/waffle/screenSnip/WRegionSelectionPanel.qml` | modify — Edit opens the editor |
| `panelFamilies/IllogicalImpulseFamily.qml` | modify — instantiate the overlay |
| `panelFamilies/WaffleFamily.qml` | modify — instantiate the overlay |
| `GlobalStates.qml` | modify — `screenshotEditorOpen` |
| `modules/ii/settings/pages/ToolsConfig.qml` | modify — settings UI |
| `modules/ii/settings/DashboardSettingsCatalog.qml` | modify — catalog entries |
| `tests/shell-tests/tst_screenshot_editor.qml` | new — logic tests |
| `tests/shell-tests/shell.qml` | modify — test registration |
| `tests/test_screenshot_editor_render.sh` | new — pixel-level render check |
| `tests/functional-coverage.sh` | modify — coverage map |
| `README.md` | modify — document the feature |

## Decisions made in this document (proposals the user can veto)

- Clipboard is the default exit; saving to disk is an explicit action.
- MVP tools: pen, highlighter, eraser, line, arrow, rectangle, ellipse; text is
  the first follow-up.
- The native backend becomes the default, with Satty/Swappy kept as options.
- The editor opens only on the snip's monitor, like the region selector.
- Both panel families (IllogicalImpulse and Waffle) get the editor.
- One editor session at a time; the source image is snapshotted on open.
- Satty users keep Satty after the migration; everyone else gets the native
  editor.
- `addStroke` is part of the public IPC surface (used by the render test and
  available to scripts).
