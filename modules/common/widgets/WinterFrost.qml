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

    // Deterministic pseudo-random crystal needles along the four edges.
    // Painted once per size change; a fixed seed keeps the pattern stable.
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
            ctx.strokeStyle = "rgba(255, 255, 255, 0.6)";
            ctx.lineWidth = 1;
            ctx.lineCap = "round";
            const count = Math.max(8, Math.round((w + h) / 26));
            for (let i = 0; i < count; ++i) {
                const edge = i % 4;
                let x, y, nx, ny; // position and inward normal
                if (edge === 0) { x = rand() * w; y = 0; nx = 0; ny = 1; }
                else if (edge === 1) { x = rand() * w; y = h; nx = 0; ny = -1; }
                else if (edge === 2) { x = 0; y = rand() * h; nx = 1; ny = 0; }
                else { x = w; y = rand() * h; nx = -1; ny = 0; }
                const len = 3 + rand() * 7;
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
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
}
