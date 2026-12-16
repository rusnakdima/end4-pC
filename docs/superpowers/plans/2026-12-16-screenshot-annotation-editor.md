# Native screenshot annotation editor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a native in-shell screenshot annotation editor (pen with arbitrary color, highlighter, eraser, shapes, undo/redo, copy/save) and route the region selector's Edit action to it, keeping Satty/Swappy as optional backends.

**Architecture:** A `ScreenshotEditor` service owns the session, stroke history, color math and export. A `PanelWindow` overlay hosts a clipped screenshot canvas (`Image.sourceClipRect` + one `Shape` per stroke), a toolbar and an HSV color picker. Both snip call sites (illogical-impulse and waffle) open the editor instead of spawning an external app when the effective backend is `native`.

**Tech Stack:** Quickshell / Qt 6 QML, `QtQuick.Shapes`, `Quickshell.Io` Process/IPC, hosted QML tests (`tests/run-shell-tests.sh`), ImageMagick for pixel checks.

**Spec:** `docs/superpowers/specs/2026-12-16-screenshot-annotation-editor-design.md`

## Global Constraints

- Colors, radii and fonts come from `Appearance`; no hardcoded hex outside test fixtures and the pen's default palette.
- Every new config default goes into **both** `modules/common/Config.qml` and `defaults/system-config.json`.
- The working tree already carries an unrelated in-progress change (image-search upload) in `ScreenshotAction.qml`, `Config.qml`, `defaults/system-config.json`, `tests/shell-tests/shell.qml` and `SettingsOptionCatalogData.qml`. Never `git add -A` or `git commit -a`; stage explicit paths only, and leave a shared file uncommitted (and say so) when it also contains the pre-existing change.
- Reusable math lives in `services/ScreenshotEditor.qml`; view files stay thin. If a view file ends up with named JS functions, add it to `tests/coverage-exemptions.txt` with a one-line reason (visual-only, covered by the render check) or map it to the test that covers it.
- The editor must work with no `satty`/`swappy` installed; the external backends remain optional.
- Coordinates handed to the editor are physical pixels (`region * monitorScale`), matching `RegionSelection.snip()`.
- Hosted tests need a live Wayland session. No display means "not run", never a pass.

## Review Focus

1. **HiDPI / secondary monitor:** region is physical; a 2x monitor must crop and draw in the right place, and the brush must look the size the toolbar says. Covered by `cropRect` and `fitScale` tests (Task 2), with the two call sites routed through `cropRect` in Task 6.
2. **Tiny or huge selections:** a 1x1 region must not crash, and a full-screen region must fit the card while exporting at native size. Covered by `fitScale` edge cases (Task 2).
3. **Reopening while dirty:** a second snip must never silently destroy strokes. Covered by the pending-open tests (Task 5).
4. **Shared temp screenshot overwritten:** the editor must draw on a stable snapshot, not on `image-<screen>`. Covered by the snapshot test (Task 5).
5. **Empty canvas / failed grab:** copying with no strokes must still yield the plain screenshot, and a failed grab must be reported, not silently "Copied". Covered by `exportTo` returning false without a canvas (Task 7) and the render script's plain-image check (Task 7).

---

### Task 1: Backend setting and precedence

**Files:**
- Modify: `modules/common/Config.qml` (`regionSelector.annotation`, new `screenshotEditor` group)
- Modify: `defaults/system-config.json` (same keys)
- Modify: `modules/common/utils/ScreenshotAction.qml` (Edit command)
- Test: `tests/shell-tests/tst_screenshot_editor.qml` (new)
- Modify: `tests/shell-tests/shell.qml` (register the test file)

**Interfaces:**
- Consumes: `Config` singleton.
- Produces: `ScreenshotAction.effectiveBackend(backend: string, useSatty: bool) -> string`, `ScreenshotAction.currentAnnotationBackend() -> string`; config paths `regionSelector.annotation.backend` (`"native" | "satty" | "swappy"`), `regionSelector.annotation.useSatty` (legacy), `screenshotEditor.{defaultTool, brushSize, maxHistory, recentColorLimit}`.

- [ ] **Step 1: Write the failing test**

Create `tests/shell-tests/tst_screenshot_editor.qml`:

```qml
import QtQuick
import QtTest
import qs.modules.common.utils

TestCase {
    name: "ScreenshotEditor"

    function test_backend_precedence() {
        compare(ScreenshotAction.effectiveBackend("native", false), "native");
        compare(ScreenshotAction.effectiveBackend("native", true), "satty");
        compare(ScreenshotAction.effectiveBackend("satty", false), "satty");
        compare(ScreenshotAction.effectiveBackend("swappy", true), "swappy");
        compare(ScreenshotAction.effectiveBackend(undefined, false), "native");
    }
}
```

Register `"tst_screenshot_editor.qml"` in the `testFiles` array of `tests/shell-tests/shell.qml`.

- [ ] **Step 2: Run test to verify it fails**

Run: `tests/run-shell-tests.sh`
Expected: FAIL in `tst_screenshot_editor.qml` with a reference error for `effectiveBackend` (the harness still prints the summary line).

- [ ] **Step 3: Implement the config and the pure function**

In `Config.qml`, inside `regionSelector.annotation`:

```qml
property string backend: "native"
property bool useSatty: false   // legacy; backend wins
```

Add a sibling group (same level as `regionSelector`):

```qml
property JsonObject screenshotEditor: JsonObject {
    property string defaultTool: "pen"
    property int brushSize: 4
    property int maxHistory: 200
    property int recentColorLimit: 8
}
```

Mirror the same keys with the same defaults in `defaults/system-config.json`.

In `ScreenshotAction.qml`:

```qml
function effectiveBackend(backend, useSatty) {
    if (backend !== undefined && backend !== null && backend !== "" && backend !== "native")
        return backend;
    return useSatty ? "satty" : "native";
}

function currentAnnotationBackend() {
    return root.effectiveBackend(Config.options.regionSelector.annotation.backend,
                                 Config.options.regionSelector.annotation.useSatty);
}
```

Replace the Edit case's `annotationCommand` source with `root.currentAnnotationBackend() === "satty" ? "satty" : "swappy"` so the external path keeps working when selected.

- [ ] **Step 4: Run test to verify it passes**

Run: `tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT ... failed=0` and `tst_screenshot_editor.qml passed=1`.

- [ ] **Step 5: Compile check**

Run: `tests/qml-compile-check.sh modules/common/Config.qml modules/common/utils/ScreenshotAction.qml`
Expected: no diagnostics.

- [ ] **Step 6: Commit**

```bash
git add modules/common/Config.qml modules/common/utils/ScreenshotAction.qml tests/shell-tests/tst_screenshot_editor.qml tests/shell-tests/shell.qml
# defaults/system-config.json only if its diff is exclusively yours (it currently is not)
git commit -m "feat(screenshot-editor): add annotation backend setting and precedence"
```

---

### Task 2: Service core — stroke history, simplification, HSV, hit test

**Files:**
- Create: `services/ScreenshotEditor.qml`
- Test: `tests/shell-tests/tst_screenshot_editor.qml` (extend)

**Interfaces:**
- Consumes: `Config`, `Appearance` (via `qs.modules.common`).
- Produces (later tasks rely on these exact names):
  - properties `strokes: var`, `history: var`, `future: var`, `recentColors: var`, `readonly dirty: bool`, `readonly maxHistory: int`
  - `addStroke(stroke: var): void` (an `eraser` stroke removes hit strokes in one undoable step)
  - `undo(): void`, `redo(): void`, `clear(): void`
  - `simplifiedPoints(points: var, minDistance: real): var`
  - `hsvToColor(h: real, s: real, v: real): color`, `colorToHsv(color: color): var` → `{h: 0..360, s, v}`
  - `strokeHit(stroke: var, point: var, radius: real): bool`
  - `fitScale(imageWidth: real, imageHeight: real, availableWidth: real, availableHeight: real): real`
  - `cropRect(x: real, y: real, width: real, height: real, scale: real): var` → `{x, y, width, height}` in physical pixels
  - `pushRecentColor(color: color): void`

- [ ] **Step 1: Write the failing tests**

Append to `tst_screenshot_editor.qml` (import `qs.services`):

```qml
function init() {
    ScreenshotEditor.strokes = [];
    ScreenshotEditor.history = [];
    ScreenshotEditor.future = [];
    ScreenshotEditor.recentColors = [];
}

function test_history_undo_redo() {
    ScreenshotEditor.addStroke({ tool: "pen", color: "#ff0000", width: 4, points: [{x: 0, y: 0}, {x: 10, y: 10}] });
    ScreenshotEditor.addStroke({ tool: "pen", color: "#00ff00", width: 4, points: [{x: 5, y: 5}] });
    compare(ScreenshotEditor.strokes.length, 2);
    verify(ScreenshotEditor.dirty);
    ScreenshotEditor.undo();
    compare(ScreenshotEditor.strokes.length, 1);
    ScreenshotEditor.undo();
    compare(ScreenshotEditor.strokes.length, 0);
    verify(!ScreenshotEditor.dirty);
    ScreenshotEditor.redo();
    compare(ScreenshotEditor.strokes.length, 1);
}

function test_eraser_is_one_undoable_step() {
    ScreenshotEditor.addStroke({ tool: "pen", color: "#ff0000", width: 2, points: [{x: 0, y: 0}, {x: 10, y: 0}] });
    ScreenshotEditor.addStroke({ tool: "eraser", color: "#ffffff", width: 4, points: [{x: 5, y: 0}] });
    compare(ScreenshotEditor.strokes.length, 0);
    ScreenshotEditor.undo();
    compare(ScreenshotEditor.strokes.length, 1);
}

function test_point_simplification() {
    const out = ScreenshotEditor.simplifiedPoints([{x: 0, y: 0}, {x: 1, y: 0}, {x: 5, y: 0}, {x: 20, y: 0}], 4);
    compare(out.length, 3);
    compare(out[1].x, 5);
}

function test_hsv_round_trip() {
    compare(ScreenshotEditor.hsvToColor(0, 1, 1).toString(), "#ff0000");
    const hsv = ScreenshotEditor.colorToHsv(Qt.rgba(0, 1, 0, 1));
    compare(Math.round(hsv.h), 120);
    compare(Math.round(hsv.v * 100), 100);
}

function test_eraser_hit_test() {
    const stroke = { tool: "pen", width: 2, points: [{x: 0, y: 0}, {x: 10, y: 0}] };
    verify(ScreenshotEditor.strokeHit(stroke, {x: 5, y: 0}, 1));
    verify(!ScreenshotEditor.strokeHit(stroke, {x: 5, y: 10}, 1));
}

function test_fit_scale() {
    compare(ScreenshotEditor.fitScale(100, 100, 200, 200), 1);
    compare(ScreenshotEditor.fitScale(200, 100, 100, 100), 0.5);
    compare(ScreenshotEditor.fitScale(0, 0, 100, 100), 1);
}

function test_crop_rect_scales_to_physical_pixels() {
    const r = ScreenshotEditor.cropRect(10, 20, 30, 40, 2);
    compare(r.x, 20);
    compare(r.y, 40);
    compare(r.width, 60);
    compare(r.height, 80);
}

function test_recent_colors_dedupe_and_cap() {
    ScreenshotEditor.pushRecentColor("#ff0000");
    ScreenshotEditor.pushRecentColor("#00ff00");
    ScreenshotEditor.pushRecentColor("#FF0000");
    compare(ScreenshotEditor.recentColors.length, 2);
    compare(ScreenshotEditor.recentColors[0], "#ff0000");
    for (let i = 0; i < 12; ++i) ScreenshotEditor.pushRecentColor(ScreenshotEditor.hsvToColor(i * 20, 1, 1));
    compare(ScreenshotEditor.recentColors.length, Config.options.screenshotEditor.recentColorLimit);
}
```

Also import `qs.modules.common` for `Config`.

- [ ] **Step 2: Run tests to verify they fail**

Run: `tests/run-shell-tests.sh`
Expected: FAIL with `ScreenshotEditor is not defined` (the service file does not exist yet).

- [ ] **Step 3: Implement `services/ScreenshotEditor.qml`**

Single `Singleton`. Keep it pure where possible:

```qml
function commitHistory() {
    history.push(strokes.slice());
    if (history.length > maxHistory) history.shift();
    future = [];
}

function addStroke(stroke) {
    commitHistory();
    if (stroke.tool === "eraser") {
        const radius = (stroke.width ?? 4) / 2;
        strokes = strokes.filter(existing => !stroke.points.some(p => root.strokeHit(existing, p, radius)));
    } else {
        strokes.push(stroke);
    }
    strokes = strokes.slice();  // notify bindings
}

function undo() { if (history.length === 0) return; future.push(strokes.slice()); strokes = history.pop(); }
function redo() { if (future.length === 0) return; history.push(strokes.slice()); strokes = future.pop(); }
function clear() { if (strokes.length === 0) return; commitHistory(); strokes = []; }
```

`dirty` is `strokes.length > 0` and `maxHistory` is `Config.options.screenshotEditor.maxHistory`. `simplifiedPoints` keeps the first point and every later point at least `minDistance` from the last kept one. `strokeHit` is point-to-segment distance ≤ `radius + stroke.width / 2` over consecutive point pairs. `hsvToColor` is `Qt.hsva(h / 360, s, v, 1)`; `colorToHsv` reads `hsvHue/hsvSaturation/hsvValue`. `fitScale` returns `1` when any argument is ≤ 0, else `Math.min(1, availableWidth / imageWidth, availableHeight / imageHeight)`. `cropRect` returns `{ x: x * scale, y: y * scale, width: width * scale, height: height * scale }`. `pushRecentColor` stores `color.toString()` lowercased, moves duplicates to the front, and truncates to `Config.options.screenshotEditor.recentColorLimit`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT ... failed=0`, `tst_screenshot_editor.qml passed=9` (one backend test + eight here).

- [ ] **Step 5: Compile check + commit**

Run: `tests/qml-compile-check.sh services/ScreenshotEditor.qml`
Expected: no diagnostics.

```bash
git add services/ScreenshotEditor.qml tests/shell-tests/tst_screenshot_editor.qml
git commit -m "feat(screenshot-editor): stroke history, point simplification and color helpers"
```

---

### Task 3: Canvas and stroke renderer

**Files:**
- Create: `modules/ii/screenshotEditor/AnnotationStroke.qml`
- Create: `modules/ii/screenshotEditor/AnnotationCanvas.qml`

**Interfaces:**
- Consumes: `ScreenshotEditor.brushSize`, `tool`, `color`, `strokes`; `fitScale`.
- Produces: `AnnotationCanvas` properties `sourcePath: string`, `region: var` (`{x,y,width,height}`, empty means full image), `strokes: var`, `tool: string`, `color: color`, `brushSize: real`, `viewScale: real`; signal `strokeFinished(var stroke)`.

- [ ] **Step 1: Compile check before (expected to fail)**

Run: `tests/qml-compile-check.sh modules/ii/screenshotEditor`
Expected: error that the directory/files do not exist.

- [ ] **Step 2: Implement `AnnotationStroke.qml`**

One `Shape` per stroke. Freehand/highlighter use a `ShapePath` with `PathPolyline`; line/arrow use `PathLine` plus an arrow-head polyline; rectangle uses `PathRectangle`; ellipse uses `PathAngleArc`. `strokeColor: stroke.color`, `strokeWidth: Math.max(1, stroke.width)`, `capStyle: ShapePath.RoundCap`, `joinStyle: ShapePath.RoundJoin`, `fillColor: "transparent"`. Highlighter sets the whole item's `opacity` to `0.4`.

- [ ] **Step 3: Implement `AnnotationCanvas.qml`**

`Item` whose size is the region (or the loaded image's implicit size when `region` is empty). Children:

```qml
Image {
    id: sourceImage
    anchors.fill: parent
    source: root.sourcePath
    sourceClipRect: root.region && root.region.width > 0
        ? Qt.rect(root.region.x, root.region.y, root.region.width, root.region.height)
        : undefined
    fillMode: Image.Pad
}
Repeater { model: root.strokes; delegate: AnnotationStroke { stroke: modelData } }
AnnotationStroke { id: liveStroke; visible: root.drawing; stroke: root.liveStroke }
MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton
    onPressed: mouse => { /* start: livePoints = [point]; drawing = true */ }
    onPositionChanged: mouse => { /* append when distance >= 2 */ }
    onReleased: mouse => { /* build the stroke, emit strokeFinished, drawing = false */ }
}
```

The canvas sits inside a scaled wrapper, so Qt maps mouse coordinates into native image pixels automatically; do not divide by `viewScale` for coordinates. Stroke width is the exception: store `width: Math.max(1, root.brushSize / root.viewScale)` so the drawn line looks `brushSize` on screen and stays correct at native export. Shape tools record `start`/`end`; the eraser records `tool: "eraser"` points.

If `Image.sourceClipRect` does not render correctly under Quickshell, fall back to a `Process` that runs `magick <source> -crop <w>x<h>+<x>+<y> +repage <tmp>` and points the `Image` at the temp file with no clip rect. The clip-rect path is preferred (no temp file); the fallback is one self-contained change in this file.

- [ ] **Step 4: Compile check after**

Run: `tests/qml-compile-check.sh modules/ii/screenshotEditor`
Expected: no diagnostics.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/screenshotEditor/AnnotationStroke.qml modules/ii/screenshotEditor/AnnotationCanvas.qml
git commit -m "feat(screenshot-editor): annotation canvas and stroke renderer"
```

---

### Task 4: Toolbar and color picker

**Files:**
- Create: `modules/ii/screenshotEditor/AnnotationToolbar.qml`
- Create: `modules/ii/screenshotEditor/ColorPickerPopup.qml`

**Interfaces:**
- Consumes: `ScreenshotEditor` (`tool`, `color`, `brushSize`, `undo`, `redo`, `clear`, `recentColors`, `pushRecentColor`), `AnnotationCanvas.strokeFinished`.
- Produces: `AnnotationToolbar` signals `colorRequested()`; `ColorPickerPopup` property `selectedColor: color`, signal `colorSelected(color color)`.

- [ ] **Step 1: Compile check before (expected to fail)**

Run: `tests/qml-compile-check.sh modules/ii/screenshotEditor`
Expected: error for the two missing files.

- [ ] **Step 2: Implement `AnnotationToolbar.qml`**

Use the existing `Toolbar`/`IconToolbarButton`/`StyledToolTip` widgets from `qs.modules.common.widgets` (same as `modules/ii/regionSelector/OptionsToolbar.qml`). Tool buttons: pen, highlighter, eraser, line, arrow, rect, ellipse, each setting `ScreenshotEditor.tool`. Then a color swatch button (`colorRequested()`), size `[`/`]` buttons (1..32), and undo/redo/clear. Copy, save, close and their shortcuts are added in Task 7/5 once the underlying service functions exist. All handlers are inline.

- [ ] **Step 3: Implement `ColorPickerPopup.qml`**

`Popup` containing a hue strip and an SV square drawn with `Canvas` in `onPaint` (inline), a hex `TextField`, and two swatch rows: `Appearance` colors and `ScreenshotEditor.recentColors`. Every change sets `selectedColor`; closing calls `ScreenshotEditor.pushRecentColor(selectedColor)`. Conversion goes through `ScreenshotEditor.hsvToColor` / `colorToHsv`.

- [ ] **Step 4: Compile check after**

Run: `tests/qml-compile-check.sh modules/ii/screenshotEditor`
Expected: no diagnostics.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/screenshotEditor/AnnotationToolbar.qml modules/ii/screenshotEditor/ColorPickerPopup.qml
git commit -m "feat(screenshot-editor): annotation toolbar and HSV color picker"
```

---

### Task 5: Overlay window and session lifecycle

**Files:**
- Create: `modules/ii/screenshotEditor/ScreenshotEditorOverlay.qml`
- Modify: `services/ScreenshotEditor.qml` (session state)
- Modify: `GlobalStates.qml` (`screenshotEditorOpen`)
- Modify: `panelFamilies/IllogicalImpulseFamily.qml`, `panelFamilies/WaffleFamily.qml`
- Test: `tests/shell-tests/tst_screenshot_editor.qml` (extend)

**Interfaces:**
- Consumes: Task 2/3/4 outputs.
- Produces: `ScreenshotEditor.open: bool`, `sourcePath: string`, `sourceScreen: var`, `region: var`, `pendingOpen: var`, `snapshotPath: string`; `openFromSnip(path: string, x: real, y: real, width: real, height: real, screen: var): void`; `openPath(path: string, screen: var): void`; `confirmPendingOpen(): void`; `discardPendingOpen(): void`; `close(): void`.

- [ ] **Step 1: Write the failing lifecycle tests**

Append to `tst_screenshot_editor.qml` (import `qs.modules.common` for `Directories`):

```qml
function test_open_and_close() {
    ScreenshotEditor.openPath("/tmp/editor-fixture.png", null);
    verify(ScreenshotEditor.open);
    compare(ScreenshotEditor.sourcePath, "/tmp/editor-fixture.png");
    ScreenshotEditor.close();
    verify(!ScreenshotEditor.open);
}

function test_dirty_session_needs_confirmation() {
    ScreenshotEditor.openPath("/tmp/a.png", null);
    ScreenshotEditor.addStroke({ tool: "pen", color: "#ff0000", width: 2, points: [{x: 0, y: 0}] });
    ScreenshotEditor.openPath("/tmp/b.png", null);
    compare(ScreenshotEditor.sourcePath, "/tmp/a.png");
    verify(ScreenshotEditor.pendingOpen !== null);
    ScreenshotEditor.confirmPendingOpen();
    compare(ScreenshotEditor.sourcePath, "/tmp/b.png");
    compare(ScreenshotEditor.strokes.length, 0);
}

function test_snip_source_is_snapshotted() {
    const source = Qt.resolvedUrl("../../screenshots/1.png").toString().replace("file://", "");
    ScreenshotEditor.openFromSnip(source, 0, 0, 10, 10, null);
    tryCompare(ScreenshotEditor, "open", true);
    verify(ScreenshotEditor.snapshotPath.startsWith(Directories.screenshotTemp));
    verify(ScreenshotEditor.snapshotPath !== source);
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `tests/run-shell-tests.sh`
Expected: FAIL for the missing `openPath`/`openFromSnip`.

- [ ] **Step 3: Implement the session state**

In the service: `openPath` sets `sourcePath`, `region` (empty for a plain path), `sourceScreen`, resets `strokes/history/future`, sets `open = true`. If `open && dirty`, store `pendingOpen = { path, region, screen, snapshot: false }` and change nothing. `confirmPendingOpen()` applies it; `discardPendingOpen()` clears it. `openFromSnip` copies the shared temp screenshot to `${Directories.screenshotTemp}/annotation-<epoch>.png` with a `Process` (`cp -- src dst`) and applies the open only on exit code 0; `snapshotPath` records the copy. `close()` deletes the snapshot, clears state, and sets `GlobalStates.screenshotEditorOpen = false`. Keep `GlobalStates.screenshotEditorOpen` in sync with `open`. Add the `IpcHandler { target: "screenshotEditor" }` with `openPath(path)` and `close()` (the spec's `open` is folded into `openPath`); Task 7 adds `addStroke` and `exportTo`.

- [ ] **Step 4: Implement `ScreenshotEditorOverlay.qml` and register it**

`PanelWindow` mirroring `RegionSelection.qml`'s overlay setup (`WlrLayershell.namespace: "quickshell:screenshotEditor"`, `layer: Overlay`, `keyboardFocus: OnDemand`, `exclusionMode: Ignore`, anchored to `ScreenshotEditor.sourceScreen ?? WM.focusedScreen`). Contents: dimmed backdrop, a centered card with `AnnotationToolbar`, the canvas wrapped in a scaled `Item` (`scale: ScreenshotEditor.fitScale(...)`), the color popup, and a discard-confirmation dialog when `pendingOpen !== null`. `Keys.onPressed` handles: Esc, Ctrl+Z, Ctrl+Shift+Z/Ctrl+Y, `[`/`]`, and tool letters (`P H E L A R O`). Copy/save shortcuts arrive with the export task. Add `PanelLoader { component: ScreenshotEditorOverlay {} }` to both family files.

- [ ] **Step 5: Run tests to verify they pass**

Run: `tests/run-shell-tests.sh`
Expected: `failed=0`; the snapshot test may take a moment for the `cp` process.

- [ ] **Step 6: Compile check + commit**

Run: `tests/qml-compile-check.sh modules/ii/screenshotEditor services/ScreenshotEditor.qml GlobalStates.qml panelFamilies/IllogicalImpulseFamily.qml panelFamilies/WaffleFamily.qml`
Expected: no diagnostics.

```bash
git add modules/ii/screenshotEditor/ScreenshotEditorOverlay.qml services/ScreenshotEditor.qml GlobalStates.qml panelFamilies/IllogicalImpulseFamily.qml panelFamilies/WaffleFamily.qml tests/shell-tests/tst_screenshot_editor.qml
git commit -m "feat(screenshot-editor): overlay window and single-session lifecycle"
```

---

### Task 6: Region selector integration (both families)

**Files:**
- Modify: `modules/ii/regionSelector/RegionSelection.qml` (`snip()`)
- Modify: `modules/waffle/screenSnip/WRegionSelectionPanel.qml` (snip handler, around lines 160-175)

**Interfaces:**
- Consumes: `ScreenshotEditor.openFromSnip(...)`, `ScreenshotAction.currentAnnotationBackend()`.

- [ ] **Step 1: Add the native branch to `RegionSelection.snip()`**

Immediately after `const screenshotAction = root.getScreenshotAction();`:

```qml
if (screenshotAction === ScreenshotAction.Action.Edit
        && ScreenshotAction.currentAnnotationBackend() === "native") {
    const crop = ScreenshotEditor.cropRect(root.regionX, root.regionY,
        root.regionWidth, root.regionHeight, root.monitorScale);
    ScreenshotEditor.openFromSnip(root.screenshotPath,
        crop.x, crop.y, crop.width, crop.height, root.screen);
    root.dismiss();
    return;
}
```

- [ ] **Step 2: Add the same branch to the waffle snip handler**

In `WRegionSelectionPanel.qml`, before `const command = ScreenshotAction.getCommand(...)` (line ~164), use its own variables: `const crop = ScreenshotEditor.cropRect(dragArea.selectionX, dragArea.selectionY, dragArea.selectionWidth, dragArea.selectionHeight, root.monitorScale); ScreenshotEditor.openFromSnip(root.screenshotPath, crop.x, crop.y, crop.width, crop.height, root.screen); root.close(); return;`.

- [ ] **Step 3: Compile check**

Run: `tests/qml-compile-check.sh modules/ii/regionSelector/RegionSelection.qml modules/waffle/screenSnip/WRegionSelectionPanel.qml`
Expected: no diagnostics.

- [ ] **Step 4: Manual verification**

With the shell running: snip a small region, press Edit, confirm the editor opens on the same monitor with the region only; repeat with Satty selected in Settings (Task 8) and confirm Satty still launches.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/regionSelector/RegionSelection.qml modules/waffle/screenSnip/WRegionSelectionPanel.qml
git commit -m "feat(screenshot-editor): route region-selector Edit action to the native editor"
```

---

### Task 7: Export pipeline and render check

**Files:**
- Modify: `services/ScreenshotEditor.qml` (export)
- Modify: `modules/ii/screenshotEditor/AnnotationCanvas.qml` (publish `canvasItem`)
- Create: `tests/test_screenshot_editor_render.sh`
- Test: `tests/shell-tests/tst_screenshot_editor.qml` (extend)

**Interfaces:**
- Produces: `ScreenshotEditor.canvasItem: var`; `exportTo(path: string): bool`; `copyToClipboard(): void`; `saveToFile(path: string): void`.

- [ ] **Step 1: Write the failing test**

```qml
function test_export_without_canvas_reports_failure() {
    ScreenshotEditor.canvasItem = null;
    verify(!ScreenshotEditor.exportTo("/tmp/never.png"));
}
```

Run `tests/run-shell-tests.sh`; expected FAIL because `exportTo` does not exist.

- [ ] **Step 2: Implement export**

```qml
function exportTo(path) {
    if (root.canvasItem === null) return false;
    root.canvasItem.grabToImage(result => { result.saveToFile(path); });
    return true;
}
```

`copyToClipboard()` exports to `${Directories.screenshotTemp}/annotation-export-<epoch>.png`, then runs `wl-copy --type image/png < file && rm -f file` through a `Process`. `saveToFile(path)` is `exportTo(path)`; the overlay's Save button calls it with `Config.options.screenSnip.savePath` when set, else `~/Pictures/screenshot-<timestamp>.png`, and shows a notification with the written path. In `AnnotationCanvas.qml`, `Component.onCompleted: ScreenshotEditor.canvasItem = root` and clear it in `Component.onDestruction`. Add Copy/Save buttons to the toolbar and `Ctrl+C`/`Ctrl+S` to the overlay keys. On failure (export returns false) show the existing notification/OSD pattern with "Could not copy the annotation". The IPC `addStroke(json)` handler runs `JSON.parse(json)` and forwards to the service; `exportTo(path)` forwards as well.

- [ ] **Step 3: Run test to verify it passes**

Run: `tests/run-shell-tests.sh`
Expected: `failed=0`.

- [ ] **Step 4: Write `tests/test_screenshot_editor_render.sh`**

```bash
#!/usr/bin/env bash
# Pixel-level check of the native annotation editor. Needs a running end4-pC
# session; skips (exit 0) when the shell's IPC is not reachable.
set -euo pipefail
if ! qs -c end4-pC ipc call screenshotEditor close >/dev/null 2>&1; then
    echo "SKIP: end4-pC shell is not running (no screenshotEditor IPC)"
    exit 0
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
magick -size 200x120 xc:white "$work/fixture.png"
qs -c end4-pC ipc call screenshotEditor openPath "$work/fixture.png"
qs -c end4-pC ipc call screenshotEditor addStroke \
  '{"tool":"pen","color":"#ff0000","width":8,"points":[{"x":10,"y":10},{"x":190,"y":10}]}'
qs -c end4-pC ipc call screenshotEditor exportTo "$work/out.png"
for _ in $(seq 1 20); do [[ -s "$work/out.png" ]] && break; sleep 0.1; done
size=$(magick identify -format '%wx%h' "$work/out.png")
[[ "$size" == "200x120" ]] || { echo "FAIL: size $size"; exit 1; }
pixel=$(magick "$work/out.png" -crop 1x1+100+10 -format '%[fx:int(255*r)],%[fx:int(255*g)],%[fx:int(255*b)]' info:)
[[ "$pixel" == "255,0,0" ]] || { echo "FAIL: stroke pixel $pixel"; exit 1; }
# Plain image: no strokes must still export the untouched screenshot.
qs -c end4-pC ipc call screenshotEditor close
qs -c end4-pC ipc call screenshotEditor openPath "$work/fixture.png"
qs -c end4-pC ipc call screenshotEditor exportTo "$work/plain.png"
for _ in $(seq 1 20); do [[ -s "$work/plain.png" ]] && break; sleep 0.1; done
pixel=$(magick "$work/plain.png" -crop 1x1+100+10 -format '%[fx:int(255*r)],%[fx:int(255*g)],%[fx:int(255*b)]' info:)
[[ "$pixel" == "255,255,255" ]] || { echo "FAIL: plain pixel $pixel"; exit 1; }
qs -c end4-pC ipc call screenshotEditor close
echo "PASS: render check"
```

The white-pixel case is the "empty canvas" review point: a copy with no strokes must still produce the plain screenshot.

- [ ] **Step 5: Run the render check**

Run: `tests/test_screenshot_editor_render.sh`
Expected: `PASS: render check` (or `SKIP` when no session is running).

- [ ] **Step 6: Commit**

```bash
git add services/ScreenshotEditor.qml modules/ii/screenshotEditor/AnnotationCanvas.qml tests/test_screenshot_editor_render.sh tests/shell-tests/tst_screenshot_editor.qml
git commit -m "feat(screenshot-editor): export to clipboard and disk with a render check"
```

---

### Task 8: Settings UI, docs and final verification

**Files:**
- Modify: `modules/ii/settings/pages/ToolsConfig.qml` (Region selector section)
- Modify: `services/SettingsOptionCatalogData.qml` (search entries)
- Modify: `README.md`
- Note: no `DashboardSettingsCatalog.qml` card. Its card registry resolves only curated `interface:*` keys; adding one would touch the resolver for no user value. Settings → Tools and search cover it. This is a deliberate deviation from the spec's file list.

- [ ] **Step 1: Add the Settings controls**

Inside the existing "Region selector" `ContentSection` in `ToolsConfig.qml` (import `qs.modules.common.utils` for `ScreenshotAction` if the page does not already), add a `ContentSubsection { title: Translation.tr("Annotation editor") }` with:

```qml
ConfigSelectionArray {
    text: Translation.tr("Editor")
    icon: "draw"
    currentValue: ScreenshotAction.currentAnnotationBackend()
    onSelected: newValue => {
        Config.options.regionSelector.annotation.backend = newValue;
        Config.options.regionSelector.annotation.useSatty = false;
    }
    options: [
        { icon: "draw", value: "native", displayName: Translation.tr("Native (end4-pC)") },
        { icon: "edit", value: "satty", displayName: "Satty" },
        { icon: "brush", value: "swappy", displayName: "Swappy" }
    ]
}
ConfigSelectionArray {
    text: Translation.tr("Default tool")
    icon: "stylus"
    currentValue: Config.options.screenshotEditor.defaultTool
    onSelected: newValue => { Config.options.screenshotEditor.defaultTool = newValue; }
    options: [
        { icon: "stylus", value: "pen", displayName: Translation.tr("Pen") },
        { icon: "highlight", value: "highlighter", displayName: Translation.tr("Highlighter") },
        { icon: "ink_eraser", value: "eraser", displayName: Translation.tr("Eraser") }
    ]
}
ConfigSpinBox {
    icon: "line_weight"
    text: Translation.tr("Brush size")
    value: Config.options.screenshotEditor.brushSize
    from: 1
    to: 32
    stepSize: 1
    onValueChanged: { Config.options.screenshotEditor.brushSize = value; }
}
```

Add matching entries to `SettingsOptionCatalogData.qml` by copying the shape of an existing `select` option line (`pageId: "tools"`, section `"Region selector (screen snipping/Google Lens)"`, subsection `"Annotation editor"`).

- [ ] **Step 2: Document in README**

Add a short "🖊️ Screenshot annotation editor" subsection next to the other screenshot features: Edit (or right-click on Copy) opens an in-shell editor with pen, highlighter, eraser and shapes; any color from the HSV picker, theme palette or recent colors; undo/redo; copy or save; Satty/Swappy remain selectable in Settings → Tools.

- [ ] **Step 3: Full verification**

Run, in order, and report actual output:

```bash
tests/qml-compile-check.sh
tests/run-shell-tests.sh
tests/functional-coverage.sh
tests/test_screenshot_editor_render.sh
```

Expected: compile check clean; `SHELL_TEST_RESULT ... failed=0`; coverage exits 0 (add a justified exemption for a visual-only file if it reports one); render check PASS or SKIP without a session.

- [ ] **Step 4: Manual checklist**

Snip → Edit → draw with two colors → undo/redo → copy → paste into another app; save to disk and open it; snip on a secondary monitor; reopen while dirty and confirm the discard dialog; switch backend to Satty and confirm the old flow.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/settings/pages/ToolsConfig.qml services/SettingsOptionCatalogData.qml README.md
git commit -m "feat(screenshot-editor): settings, search entries and documentation"
```
