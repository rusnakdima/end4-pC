import QtQuick
import qs
import qs.modules.common

/**
 * Seasonal film for a panel surface: a soft haze that thickens toward the
 * edges, plus corner flourishes clipped to the panel's rounded outline.
 * Purely decorative - put it above the panel's background and below its content.
 *
 * The colours deliberately stay season-authentic in both light and dark mode:
 *   - winter: cold white-blue frost haze + crystal needles
 *   - spring: soft blush/dew sheen + tiny dew drops & blossom buds
 *   - summer: warm sunlit glow + corner sunbeams
 *   - autumn: cozy amber haze + delicate curved twig/vein flourishes
 */
Item {
    id: root
    property string season: GlobalStates.activeSeason
    property color frostColor: season === "spring" ? "#ffe4ec"
        : season === "summer" ? "#fff0be"
        : season === "autumn" ? "#ffd4a3"
        : "#eaf4ff"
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

    // Corner details grow from the four corners and taper toward the middle
    // of each edge. Painted once per size or season change; a fixed seed
    // keeps the pattern stable.
    Canvas {
        id: overlayCanvas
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

            // Clip to the actual rounded outline so nothing paints into the
            // transparent area outside a pill.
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

            // One corner: the arc centre, its radius, and the arc's angle
            // range (canvas angles: 0 = +x, PI/2 = +y).
            const corners = [
                { cx: rtl, cy: rtl, r: rtl, a0: Math.PI, a1: Math.PI * 1.5 },
                { cx: w - rtr, cy: rtr, r: rtr, a0: Math.PI * 1.5, a1: Math.PI * 2 },
                { cx: w - rbr, cy: h - rbr, r: rbr, a0: 0, a1: Math.PI * 0.5 },
                { cx: rbl, cy: h - rbl, r: rbl, a0: Math.PI * 0.5, a1: Math.PI }
            ];

            const s = root.season;

            // Soft corner glow pooling under the edge details.
            const glowRgb = s === "spring" ? "255, 214, 226"
                : s === "summer" ? "255, 232, 160"
                : s === "autumn" ? "245, 178, 118"
                : "235, 245, 255";
            const glowAlpha = s === "summer" ? 0.2 : 0.12;
            for (const corner of corners) {
                const glowRadius = Math.max(14, corner.r + Math.min(w, h) * (s === "summer" ? 0.35 : 0.2));
                const glow = ctx.createRadialGradient(corner.cx, corner.cy, 0,
                                                     corner.cx, corner.cy, glowRadius);
                glow.addColorStop(0, `rgba(${glowRgb}, ${glowAlpha})`);
                glow.addColorStop(1, `rgba(${glowRgb}, 0)`);
                ctx.fillStyle = glow;
                ctx.fillRect(0, 0, w, h);
            }

            if (s === "spring") {
                // Tiny blush buds and dew drops along the rounded corners.
                for (const corner of corners) {
                    const steps = 4;
                    for (let i = 0; i < steps; ++i) {
                        const t = (i + 0.5) / steps;
                        const angle = corner.a0 + (corner.a1 - corner.a0) * t;
                        const inset = 3 + rand() * 3.5;
                        const x = corner.cx + Math.max(0, corner.r - inset) * Math.cos(angle);
                        const y = corner.cy + Math.max(0, corner.r - inset) * Math.sin(angle);
                        ctx.fillStyle = i % 2 === 0
                            ? `rgba(255, 198, 214, ${0.42 + rand() * 0.28})`
                            : `rgba(255, 255, 255, ${0.38 + rand() * 0.25})`;
                        ctx.beginPath();
                        ctx.arc(x, y, 1.1 + rand() * 1.3, 0, Math.PI * 2);
                        ctx.fill();
                    }
                }
                return;
            }

            if (s === "summer") {
                // Crisp warm sunlight rim along the top edge.
                const shine = ctx.createLinearGradient(0, 0, w, 0);
                shine.addColorStop(0, "rgba(255, 240, 180, 0.05)");
                shine.addColorStop(0.5, "rgba(255, 246, 200, 0.35)");
                shine.addColorStop(1, "rgba(255, 240, 180, 0.05)");
                ctx.strokeStyle = shine;
                ctx.lineWidth = 1.4;
                ctx.beginPath();
                ctx.moveTo(rtl, 0.7);
                ctx.lineTo(w - rtr, 0.7);
                ctx.stroke();
                return;
            }

            if (s === "autumn") {
                // Warm curved twig/vein flourishes near each corner.
                ctx.strokeStyle = "rgba(218, 128, 62, 0.38)";
                ctx.lineWidth = 1;
                ctx.lineCap = "round";
                for (const corner of corners) {
                    const mid = (corner.a0 + corner.a1) / 2;
                    const x0 = corner.cx + corner.r * Math.cos(mid);
                    const y0 = corner.cy + corner.r * Math.sin(mid);
                    const nx = -Math.cos(mid);
                    const ny = -Math.sin(mid);
                    const px = -ny;
                    const py = nx;
                    const len = 8 + rand() * 6;
                    ctx.beginPath();
                    ctx.moveTo(x0, y0);
                    ctx.quadraticCurveTo(
                        x0 + nx * len * 0.5 + px * 3,
                        y0 + ny * len * 0.5 + py * 3,
                        x0 + nx * len,
                        y0 + ny * len
                    );
                    ctx.stroke();
                }
                return;
            }

            // Winter (default): three-armed frost crystal needles growing
            // inward from the corners.
            ctx.strokeStyle = "rgba(255, 255, 255, 0.5)";
            ctx.lineWidth = 1;
            ctx.lineCap = "round";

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

            for (const corner of corners) {
                if (corner.r <= 0) {
                    // Square corner: needles from the corner point, one per
                    // direction.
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

    onSeasonChanged: overlayCanvas.requestPaint()
    onIntensityChanged: overlayCanvas.requestPaint()
}
