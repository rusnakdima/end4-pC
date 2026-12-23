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

            // Effective per-corner radii, clamped like a Rectangle clamps them.
            const limit = Math.min(w, h) / 2;
            const rtl = Math.min(root.topLeftRadius, limit);
            const rtr = Math.min(root.topRightRadius, limit);
            const rbr = Math.min(root.bottomRightRadius, limit);
            const rbl = Math.min(root.bottomLeftRadius, limit);

            // Clip to the actual rounded outline: frost on a pill must not
            // paint into the transparent area outside the capsule.
            ctx.beginPath();
            ctx.moveTo(rtl, 0);
            ctx.lineTo(w - rtr, 0);
            ctx.arc(w - rtr, rtr, rtr, -Math.PI / 2, 0);
            ctx.lineTo(w, h - rbr);
            ctx.arc(w - rbr, h - rbr, rbr, 0, Math.PI / 2);
            ctx.lineTo(rbl, h);
            ctx.arc(rbl, h - rbl, rbl, Math.PI / 2, Math.PI);
            ctx.lineTo(0, rtl);
            ctx.arc(rtl, rtl, rtl, Math.PI, Math.PI * 1.5);
            ctx.closePath();
            ctx.clip();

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

            // One corner: the arc centre, its radius, and the arc's angle
            // range (canvas angles: 0 = +x, PI/2 = +y).
            const corners = [
                { cx: rtl, cy: rtl, r: rtl, a0: Math.PI, a1: Math.PI * 1.5 },
                { cx: w - rtr, cy: rtr, r: rtr, a0: Math.PI * 1.5, a1: Math.PI * 2 },
                { cx: w - rbr, cy: h - rbr, r: rbr, a0: 0, a1: Math.PI * 0.5 },
                { cx: rbl, cy: h - rbl, r: rbl, a0: Math.PI * 0.5, a1: Math.PI }
            ];

            // Icy glow pooling in the corners, under the crystals.
            for (const corner of corners) {
                const glowRadius = Math.max(14, corner.r + Math.min(w, h) * 0.2);
                const glow = ctx.createRadialGradient(corner.cx, corner.cy, 0,
                                                     corner.cx, corner.cy, glowRadius);
                glow.addColorStop(0, "rgba(235, 245, 255, 0.12)");
                glow.addColorStop(1, "rgba(235, 245, 255, 0)");
                ctx.fillStyle = glow;
                ctx.fillRect(0, 0, w, h);
            }

            for (const corner of corners) {
                if (corner.r <= 0) {
                    // Square corner: needles from the corner point, one per
                    // direction, like before.
                    const sx = corner.cx === 0 ? 1 : -1;
                    const sy = corner.cy === 0 ? 1 : -1;
                    crystal(corner.cx, corner.cy, 0, sy, 4 + rand() * 8);
                    crystal(corner.cx, corner.cy, sx, 0, 4 + rand() * 8);
                    continue;
                }
                // Follow the arc: needles sit on the visible outline and
                // grow inward, longest near the corner's diagonal.
                const steps = 6;
                for (let i = 0; i < steps; ++i) {
                    const t = (i + 0.5) / steps;
                    const angle = corner.a0 + (corner.a1 - corner.a0) * t;
                    const x = corner.cx + corner.r * Math.cos(angle);
                    const y = corner.cy + corner.r * Math.sin(angle);
                    const nx = -Math.cos(angle);
                    const ny = -Math.sin(angle);
                    const strength = Math.sin(t * Math.PI);
                    const len = 2 + strength * (6 + rand() * 8);
                    crystal(x, y, nx, ny, len);
                }
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }
}
