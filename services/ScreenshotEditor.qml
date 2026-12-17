pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell

/**
 * State, history and geometry helpers for the native screenshot annotation
 * editor (end4-pC's in-shell replacement for Satty/Swappy).
 *
 * The service is deliberately pure where it can be: stroke history, point
 * simplification, colour conversion and hit testing all live here so the
 * views stay thin and these helpers are unit-testable without a window.
 */
Singleton {
    id: root

    readonly property int maxHistory: Config.options.screenshotEditor.maxHistory
    readonly property bool dirty: strokes.length > 0

    property var strokes: []
    property var history: []
    property var future: []
    property var recentColors: []

    // --- Stroke history ---------------------------------------------------

    function commitHistory() {
        history.push(strokes.slice());
        if (history.length > root.maxHistory) history.shift();
        future = [];
    }

    function addStroke(stroke) {
        root.commitHistory();
        if (stroke.tool === "eraser") {
            const radius = (stroke.width ?? 4) / 2;
            const eraserPoints = stroke.points ?? [];
            strokes = strokes.filter(existing => !eraserPoints.some(p => root.strokeHit(existing, p, radius)));
        } else {
            strokes = strokes.concat([stroke]);
        }
    }

    function undo() {
        if (history.length === 0) return;
        future.push(strokes.slice());
        strokes = history.pop();
    }

    function redo() {
        if (future.length === 0) return;
        history.push(strokes.slice());
        strokes = future.pop();
    }

    function clear() {
        if (strokes.length === 0) return;
        root.commitHistory();
        strokes = [];
    }

    // --- Geometry ---------------------------------------------------------

    /**
     * Drop points closer than minDistance to the last kept one. Drawing can
     * produce a point per pixel of pointer travel; this bounds the stroke
     * size without visibly changing its shape.
     */
    function simplifiedPoints(points, minDistance) {
        if (!points || points.length === 0) return [];
        const kept = [points[0]];
        for (let i = 1; i < points.length; ++i) {
            const last = kept[kept.length - 1];
            const p = points[i];
            if (Math.hypot(p.x - last.x, p.y - last.y) >= minDistance) kept.push(p);
        }
        return kept;
    }

    /** Distance from a point to the segment a-b. */
    function segmentDistance(p, a, b) {
        const dx = b.x - a.x;
        const dy = b.y - a.y;
        const lengthSquared = dx * dx + dy * dy;
        let t = lengthSquared === 0 ? 0 : ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared;
        t = Math.max(0, Math.min(1, t));
        return Math.hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy));
    }

    /** Whether an eraser point is close enough to hit the stroke. */
    function strokeHit(stroke, point, radius) {
        const padding = radius + (stroke.width ?? 0) / 2;
        const points = stroke.points ?? [];
        if (points.length === 1) return Math.hypot(point.x - points[0].x, point.y - points[0].y) <= padding;
        for (let i = 1; i < points.length; ++i) {
            if (root.segmentDistance(point, points[i - 1], points[i]) <= padding) return true;
        }
        return false;
    }

    /** Scale that fits an image inside an available area, never enlarging. */
    function fitScale(imageWidth, imageHeight, availableWidth, availableHeight) {
        if (imageWidth <= 0 || imageHeight <= 0 || availableWidth <= 0 || availableHeight <= 0) return 1;
        return Math.min(1, availableWidth / imageWidth, availableHeight / imageHeight);
    }

    /** Selection rectangle in physical pixels, as the screenshot is stored. */
    function cropRect(x, y, width, height, scale) {
        return { x: x * scale, y: y * scale, width: width * scale, height: height * scale };
    }

    // --- Colour -----------------------------------------------------------

    function hsvToColor(h, s, v) {
        return Qt.hsva(h / 360, s, v, 1);
    }

    function colorToHsv(color) {
        return { h: color.hsvHue * 360, s: color.hsvSaturation, v: color.hsvValue };
    }

    function pushRecentColor(color) {
        const hex = color.toString().toLowerCase();
        const next = recentColors.filter(existing => existing !== hex);
        next.unshift(hex);
        recentColors = next.slice(0, Config.options.screenshotEditor.recentColorLimit);
    }
}
