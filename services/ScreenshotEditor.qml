pragma Singleton
pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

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

    // --- Session ----------------------------------------------------------

    property bool open: false
    property string sourcePath: ""
    property var sourceScreen: null
    property var region: ({})
    property var pendingOpen: null
    property string snapshotPath: ""

    // --- Tool state -------------------------------------------------------

    property string tool: Config.options.screenshotEditor.defaultTool
    property color color: Appearance.colors.colPrimary
    property real brushSize: Config.options.screenshotEditor.brushSize

    // --- Export -----------------------------------------------------------

    property var canvasItem: null
    property string pendingCopyPath: ""
    property var pendingSave: null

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

    // --- Session lifecycle ------------------------------------------------

    function openPath(path, screen) {
        root.requestOpen({ path: path, region: ({}), screen: screen, snapshot: false });
    }

    /** Open a region of the region selector's per-monitor temp screenshot. */
    function openFromSnip(path, x, y, width, height, screen) {
        root.requestOpen({
            path: path,
            region: { x: x, y: y, width: width, height: height },
            screen: screen,
            snapshot: true
        });
    }

    function requestOpen(request) {
        if (root.open && root.dirty) {
            root.pendingOpen = request;
            return;
        }
        if (request.snapshot) {
            root.startSnapshot(request);
            return;
        }
        root.applyOpen(request, request.path);
    }

    function applyOpen(request, path) {
        root.sourcePath = path;
        root.region = request.region ?? ({});
        root.sourceScreen = request.screen ?? null;
        root.strokes = [];
        root.history = [];
        root.future = [];
        root.pendingOpen = null;
        root.open = true;
        GlobalStates.screenshotEditorOpen = true;
    }

    function confirmPendingOpen() {
        if (!root.pendingOpen) return;
        const request = root.pendingOpen;
        root.pendingOpen = null;
        if (request.snapshot) root.startSnapshot(request);
        else root.applyOpen(request, request.path);
    }

    function discardPendingOpen() {
        root.pendingOpen = null;
    }

    /**
     * The region selector's screenshot file is shared per monitor and is
     * overwritten by the next snip, so the editor draws on a private copy.
     */
    function startSnapshot(request) {
        const destination = `${Directories.screenshotTemp}/annotation-${Date.now()}.png`;
        snapshotProcess.request = request;
        snapshotProcess.destination = destination;
        snapshotProcess.command = ["bash", "-c",
            `mkdir -p '${StringUtils.shellSingleQuoteEscape(Directories.screenshotTemp)}' && `
            + `cp -- '${StringUtils.shellSingleQuoteEscape(request.path)}' `
            + `'${StringUtils.shellSingleQuoteEscape(destination)}'`];
        snapshotProcess.running = true;
    }

    function close() {
        root.open = false;
        root.sourcePath = "";
        root.sourceScreen = null;
        root.region = ({});
        root.strokes = [];
        root.history = [];
        root.future = [];
        root.pendingOpen = null;
        if (root.snapshotPath !== "") {
            cleanupProcess.command = ["bash", "-c", `rm -f -- '${StringUtils.shellSingleQuoteEscape(root.snapshotPath)}'`];
            cleanupProcess.running = true;
        }
        root.snapshotPath = "";
        GlobalStates.screenshotEditorOpen = false;
    }

    // --- Export -----------------------------------------------------------

    /**
     * Render the canvas at native resolution into `path`. The save is async
     * (grabToImage), so callers that need a follow-up action (clipboard, move
     * to the final location) record it in pendingCopyPath / pendingSave first.
     * Returns false when the editor has no canvas to render.
     */
    function grabTo(path) {
        if (root.canvasItem === null) return false;
        root.canvasItem.grabToImage(result => {
            if (!result.saveToFile(path)) return;
            if (path === root.pendingCopyPath) {
                root.pendingCopyPath = "";
                copyProcess.command = ["bash", "-c",
                    `if wl-copy --type image/png < '${StringUtils.shellSingleQuoteEscape(path)}'; then `
                    + `rm -f -- '${StringUtils.shellSingleQuoteEscape(path)}'; `
                    + `else notify-send -a 'Screen Snip' 'Could not copy the annotation' ''; fi`];
                copyProcess.running = true;
            } else if (root.pendingSave !== null && path === root.pendingSave.temp) {
                const save = root.pendingSave;
                root.pendingSave = null;
                saveProcess.command = ["bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(save.directory)}' && `
                    + `mv -- '${StringUtils.shellSingleQuoteEscape(save.temp)}' '${StringUtils.shellSingleQuoteEscape(save.path)}' && `
                    + `notify-send -a 'Screen Snip' 'Screenshot saved' '${StringUtils.shellSingleQuoteEscape(save.path)}'`];
                saveProcess.running = true;
            }
        });
        return true;
    }

    function exportTo(path) {
        return root.grabTo(path);
    }

    function copyToClipboard() {
        const path = `${Directories.screenshotTemp}/annotation-export-${Date.now()}.png`;
        root.pendingCopyPath = path;
        if (!root.grabTo(path)) root.pendingCopyPath = "";
    }

    function saveToFile(path) {
        return root.grabTo(path);
    }

    /** Save next to the configured screen-snip directory, or in Pictures. */
    function saveToDefaultLocation() {
        const directory = Config.options.screenSnip.savePath !== ""
            ? Config.options.screenSnip.savePath
            : Directories.pictures;
        const stamp = new Date().toISOString().replace(/[:.]/g, "-");
        const path = `${directory}/screenshot-${stamp}.png`;
        const temp = `${Directories.screenshotTemp}/annotation-save-${Date.now()}.png`;
        root.pendingSave = { temp: temp, path: path, directory: directory };
        if (!root.grabTo(temp)) root.pendingSave = null;
    }

    IpcHandler {
        target: "screenshotEditor"

        function openPath(path: string): void { root.openPath(path, null) }
        function close(): void { root.close() }
        function addStroke(json: string): void { root.addStroke(JSON.parse(json)) }
        function exportTo(path: string): void { root.exportTo(path) }
    }

    Process {
        id: copyProcess
    }

    Process {
        id: saveProcess
    }

    Process {
        id: snapshotProcess

        property var request: null
        property string destination: ""

        onExited: (exitCode, exitStatus) => {
            const finished = snapshotProcess.request;
            if (exitCode === 0) {
                root.snapshotPath = snapshotProcess.destination;
                root.applyOpen(finished, snapshotProcess.destination);
            }
            snapshotProcess.request = null;
        }
    }

    Process {
        id: cleanupProcess
    }
}
