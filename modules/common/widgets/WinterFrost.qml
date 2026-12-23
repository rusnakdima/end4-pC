import QtQuick
import qs.modules.common

/**
 * Icy film for a panel surface: a soft frost haze that thickens toward the
 * edges, plus crystal needles growing inward from them. Purely decorative -
 * put it above the panel's background and below its content.
 *
 * The colours deliberately stay a cold white-blue in both light and dark
 * mode: frost is what winter mode looks like, not a theme accent.
 */
Item {
    id: root
    property color frostColor: "#eaf4ff"
    // 0 turns the film off without unloading it; 1 is the full effect.
    property real intensity: 1.0
    property real cornerRadius: Appearance.rounding.normal
    property real topLeftRadius: cornerRadius
    property real topRightRadius: cornerRadius
    property real bottomLeftRadius: cornerRadius
    property real bottomRightRadius: cornerRadius

    Rectangle {
        anchors.fill: parent
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: Qt.rgba(root.frostColor.r, root.frostColor.g, root.frostColor.b, 0.16 * root.intensity) }
            GradientStop { position: 0.45; color: Qt.rgba(root.frostColor.r, root.frostColor.g, root.frostColor.b, 0.03 * root.intensity) }
            GradientStop { position: 1.0; color: Qt.rgba(root.frostColor.r, root.frostColor.g, root.frostColor.b, 0.13 * root.intensity) }
        }
    }

    // Crystal needles grow from the four corners and taper toward the middle
    // of each edge, the way frost forms on a window. Painted once per size
    // change; a fixed seed keeps the pattern stable.
    Canvas {
        anchors.fill: parent
        opacity: 0.7 * root.intensity
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width;
            const h = height;
            if (w <= 0 || h <= 0) return;
            let seed = 7;
            const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
            ctx.strokeStyle = "rgba(255, 255, 255, 0.5)";
            ctx.lineWidth = 1;
            ctx.lineCap = "round";

            // One three-armed crystal: a main needle inward from (x, y)
            // with a perpendicular normal (nx, ny), plus two side branches.
            const crystal = (x, y, nx, ny, len) => {
                const px = -ny;
                const py = nx;
                ctx.beginPath();
                ctx.moveTo(x, y);
                ctx.lineTo(x + nx * len, y + ny * len);
                const bx = x + nx * len * 0.6;
                const by = y + ny * len * 0.6;
                const branch = len * 0.35;
                ctx.moveTo(bx, by);
                ctx.lineTo(bx + px * branch + nx * branch, by + py * branch + ny * branch);
                ctx.moveTo(bx, by);
                ctx.lineTo(bx - px * branch + nx * branch, by - py * branch + ny * branch);
                ctx.stroke();
            };

            const corners = [
                { x: 0, y: 0 },
                { x: w, y: 0 },
                { x: 0, y: h },
                { x: w, y: h }
            ];

            // Icy glow pooling in the corners, under the crystals.
            const glowRadius = Math.max(14, Math.min(w, h) * 0.22);
            for (const corner of corners) {
                const glow = ctx.createRadialGradient(corner.x, corner.y, 0,
                                                     corner.x, corner.y, glowRadius);
                glow.addColorStop(0, "rgba(235, 245, 255, 0.12)");
                glow.addColorStop(1, "rgba(235, 245, 255, 0)");
                ctx.fillStyle = glow;
                ctx.fillRect(0, 0, w, h);
            }

            for (const corner of corners) {
                const sx = corner.x === 0 ? 1 : -1;
                const sy = corner.y === 0 ? 1 : -1;
                for (const horizontal of [true, false]) {
                    const edgeLen = horizontal ? w : h;
                    // Stay inside the corner zone: a pill's whole edge must
                    // not fill up with needles, or the frost reads as noise.
                    const span = Math.max(9, Math.min(edgeLen * 0.3, Math.min(w, h) * 0.32));
                    for (let i = 0; i < 5; ++i) {
                        // Biased toward the corner, so the frost is densest
                        // there and thins out along the edge.
                        const d = Math.pow(rand(), 2.2) * span;
                        const strength = 1 - d / span;
                        const len = 2 + strength * (6 + rand() * 8);
                        if (horizontal) crystal(corner.x + sx * d, corner.y, 0, sy, len);
                        else crystal(corner.x, corner.y + sy * d, sx, 0, len);
                    }
                }
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
}
