import QtQuick
import qs
import qs.modules.common

/**
 * Seasonal edge dressing for the dock. The flat side is the bottom edge:
 * place it so the flat side touches the panel's exposed edge, rotate it for
 * vertical panels, and the shapes face away from the panel.
 *
 *   - winter: lumpy snow drift with crest highlight and sparkles
 *   - spring: loose clusters of fallen sakura petals
 *   - summer: warm golden sunlit rim glow with tiny floating motes
 *   - autumn: scalloped piles of overlapping autumn leaves
 *
 * `amount` runs the settling animation: 0 is a bare edge, 1 a full drift.
 */
Item {
    id: root
    property string season: GlobalStates.activeSeason
    property real amount: 1.0
    property color snowColor: "#ffffff"
    property color shadeColor: "#d5e6f5"

    Behavior on amount {
        NumberAnimation { duration: 900; easing.type: Easing.OutCubic }
    }

    Canvas {
        id: driftCanvas
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width;
            const h = height;
            if (w <= 0 || h <= 0) return;
            const usable = h * root.amount;
            if (usable <= 0) return;

            const s = root.season;
            let seed = 11;
            const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647;

            if (s === "spring") {
                // Scattered sakura petal clusters along the dock edge.
                const palette = ["#ffd6e0", "#ffe6ed", "#ffb7cb", "#fff3f6"];
                const count = Math.max(10, Math.floor(w / 16));
                for (let i = 0; i < count; ++i) {
                    const px = rand() * w;
                    const py = h - 1.5 - rand() * usable * 0.48;
                    const rx = 3 + rand() * 3.2;
                    const ry = 1.6 + rand() * 1.4;
                    ctx.save();
                    ctx.translate(px, py);
                    ctx.rotate((rand() - 0.5) * 1.1);
                    ctx.fillStyle = palette[i % palette.length];
                    ctx.globalAlpha = 0.72 + rand() * 0.25;
                    ctx.beginPath();
                    ctx.ellipse(-rx, -ry, rx * 2, ry * 2);
                    ctx.fill();
                    ctx.restore();
                }
                return;
            }

            if (s === "summer") {
                // Soft warm sunlit glow rising from the dock edge + tiny
                // floating glowing specks.
                const glow = ctx.createLinearGradient(0, h - usable * 0.85, 0, h);
                glow.addColorStop(0, "rgba(255, 232, 148, 0)");
                glow.addColorStop(1, "rgba(255, 224, 128, 0.32)");
                ctx.fillStyle = glow;
                ctx.fillRect(0, h - usable * 0.85, w, usable * 0.85);

                const specks = Math.max(6, Math.floor(w / 44));
                for (let i = 0; i < specks; ++i) {
                    const sx = rand() * w;
                    const sy = h - 2 - rand() * usable * 0.82;
                    const r = 1 + rand() * 1.6;
                    ctx.fillStyle = `rgba(255, 244, 170, ${0.45 + rand() * 0.45})`;
                    ctx.beginPath();
                    ctx.arc(sx, sy, r, 0, Math.PI * 2);
                    ctx.fill();
                }
                return;
            }

            if (s === "autumn") {
                // Overlapping russet, orange, and gold leaf piles.
                const palette = ["#c94924", "#e07a22", "#e8a52a", "#9e2e1d", "#d46224"];
                const count = Math.max(12, Math.floor(w / 14));
                for (let i = 0; i < count; ++i) {
                    const lx = rand() * w;
                    const ly = h - 2 - rand() * usable * 0.46;
                    const rx = 4 + rand() * 4;
                    const ry = 2.2 + rand() * 1.8;
                    ctx.save();
                    ctx.translate(lx, ly);
                    ctx.rotate((rand() - 0.5) * 0.9);
                    ctx.fillStyle = palette[i % palette.length];
                    ctx.globalAlpha = 0.82 + rand() * 0.16;
                    ctx.beginPath();
                    ctx.ellipse(-rx, -ry, rx * 2, ry * 2);
                    ctx.fill();
                    ctx.restore();
                }
                return;
            }

            // Winter (default): lumpy wind-blown snow bank.
            const gradient = ctx.createLinearGradient(0, h - usable, 0, h);
            gradient.addColorStop(0, root.snowColor);
            gradient.addColorStop(1, root.shadeColor);
            ctx.fillStyle = gradient;

            const lumps = [0.45, 0.8, 0.55, 0.9, 0.5, 0.72, 0.4];
            const step = w / (lumps.length - 1);
            ctx.beginPath();
            ctx.moveTo(0, h);
            ctx.lineTo(0, h - lumps[0] * usable);
            for (let i = 0; i < lumps.length - 1; ++i) {
                const x0 = i * step;
                const x1 = (i + 1) * step;
                const y0 = h - lumps[i] * usable;
                const y1 = h - lumps[i + 1] * usable;
                ctx.bezierCurveTo(x0 + step * 0.45, y0 - usable * 0.05,
                                 x1 - step * 0.45, y1 + usable * 0.08,
                                 x1, y1);
            }
            ctx.lineTo(w, h);
            ctx.closePath();
            ctx.fill();

            // A faint highlight along the crest gives the drift some body.
            ctx.strokeStyle = "rgba(255, 255, 255, 0.8)";
            ctx.lineWidth = 1;
            ctx.stroke();

            // A few sparkles catching the light on the crest.
            for (let i = 0; i < 5; ++i) {
                const sx = rand() * w;
                const sy = h - rand() * usable * 0.7;
                const r = 0.6 + rand() * 0.9;
                ctx.fillStyle = `rgba(255, 255, 255, ${0.35 + rand() * 0.45})`;
                ctx.beginPath();
                ctx.arc(sx, sy, r, 0, Math.PI * 2);
                ctx.fill();
            }
        }
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
    }

    onAmountChanged: driftCanvas.requestPaint()
    onSeasonChanged: driftCanvas.requestPaint()
}
