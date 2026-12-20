import QtQuick
import QtTest
import qs.modules.common
import qs.modules.common.utils
import qs.services

/**
 * Tests for the screenshot annotation editor: the backend precedence and the
 * pure helpers of the ScreenshotEditor service.
 */
TestCase {
    name: "ScreenshotEditor"

    // The toolbar's undo/redo enabled state binds to history/future, so those
    // properties must notify on every change (a var array mutated in place
    // does not).
    SignalSpy { id: historySpy; target: ScreenshotEditor; signalName: "historyChanged" }
    SignalSpy { id: futureSpy; target: ScreenshotEditor; signalName: "futureChanged" }

    // Each test starts from an empty editor; singletons keep state between
    // test functions otherwise.
    function init() {
        ScreenshotEditor.strokes = [];
        ScreenshotEditor.history = [];
        ScreenshotEditor.future = [];
        ScreenshotEditor.recentColors = [];
        ScreenshotEditor.open = false;
        ScreenshotEditor.sourcePath = "";
        ScreenshotEditor.pendingOpen = null;
        ScreenshotEditor.snapshotPath = "";
        ScreenshotEditor.canvasItem = null;
    }

    function test_backend_precedence() {
        compare(ScreenshotAction.effectiveBackend("native", false), "native");
        compare(ScreenshotAction.effectiveBackend("native", true), "satty");
        compare(ScreenshotAction.effectiveBackend("satty", false), "satty");
        compare(ScreenshotAction.effectiveBackend("swappy", true), "swappy");
        compare(ScreenshotAction.effectiveBackend(undefined, false), "native");
    }

    function test_native_editor_is_used_for_plain_snips() {
        verify(ScreenshotAction.usesNativeEditor(ScreenshotAction.Action.Copy, "native"));
        verify(ScreenshotAction.usesNativeEditor(ScreenshotAction.Action.Edit, "native"));
        verify(!ScreenshotAction.usesNativeEditor(ScreenshotAction.Action.Search, "native"));
        verify(!ScreenshotAction.usesNativeEditor(ScreenshotAction.Action.Copy, "satty"));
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
        // A real file the harness guarantees: its sandboxed user config layer.
        const source = Directories.userOverridePath;
        ScreenshotEditor.openFromSnip(source, 0, 0, 10, 10, null);
        tryCompare(ScreenshotEditor, "open", true);
        verify(ScreenshotEditor.snapshotPath.startsWith(Directories.screenshotTemp));
        verify(ScreenshotEditor.snapshotPath !== source);
        ScreenshotEditor.close();
    }

    function test_export_without_canvas_reports_failure() {
        ScreenshotEditor.canvasItem = null;
        verify(!ScreenshotEditor.exportTo("/tmp/never.png"));
    }

    function test_history_and_future_notify_bindings() {
        ScreenshotEditor.addStroke({ tool: "pen", color: "#ff0000", width: 2, points: [{x: 0, y: 0}] });
        const historyBefore = historySpy.count;
        ScreenshotEditor.undo();
        verify(historySpy.count > historyBefore, "undo must reassign history so bindings update");
        const futureBefore = futureSpy.count;
        ScreenshotEditor.redo();
        verify(futureSpy.count > futureBefore, "redo must reassign future so bindings update");
    }

    function test_eraser_hits_shape_strokes() {
        const rect = { tool: "rect", width: 2, start: {x: 0, y: 0}, end: {x: 100, y: 60} };
        verify(ScreenshotEditor.strokeHit(rect, {x: 50, y: 30}, 1));
        verify(!ScreenshotEditor.strokeHit(rect, {x: 300, y: 300}, 1));
    }

    function test_export_size_compensates_device_pixel_ratio() {
        const one = ScreenshotEditor.exportSize(1000, 600, 1);
        compare(one.width, 1000);
        compare(one.height, 600);
        const two = ScreenshotEditor.exportSize(1000, 600, 2);
        compare(two.width, 500);
        compare(two.height, 300);
    }

    // QML value types (color) are live references in JS: a stroke that stores
    // the property itself recolors when the user picks a new pen color.
    function test_stroke_color_is_captured_by_value() {
        ScreenshotEditor.color = "#ff0000";
        const stroke = ScreenshotEditor.makeStroke("pen", ScreenshotEditor.color, 4, [{x: 0, y: 0}]);
        ScreenshotEditor.color = "#0000ff";
        compare(String(stroke.color).toLowerCase(), "#ff0000");
    }

    // Dragging a shape moves its end point; it must not append path points.
    function test_extend_stroke_shape_moves_end() {
        const stroke = ScreenshotEditor.makeStroke("rect", "#ff0000", 4, [], {x: 0, y: 0}, {x: 0, y: 0});
        const next = ScreenshotEditor.extendStroke(stroke, {x: 50, y: 40});
        compare(next.end.x, 50);
        compare(next.end.y, 40);
        compare(next.points.length, 0);
    }

    function test_extend_stroke_pen_appends_point() {
        const stroke = ScreenshotEditor.makeStroke("pen", "#ff0000", 4, [{x: 0, y: 0}]);
        const next = ScreenshotEditor.extendStroke(stroke, {x: 10, y: 10});
        compare(next.points.length, 2);
    }

    function test_extend_stroke_pen_skips_close_points() {
        const stroke = ScreenshotEditor.makeStroke("pen", "#ff0000", 4, [{x: 0, y: 0}]);
        const next = ScreenshotEditor.extendStroke(stroke, {x: 1, y: 0});
        compare(next.points.length, 1);
    }
}
