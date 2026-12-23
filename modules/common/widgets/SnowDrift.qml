import QtQuick

/**
 * A lumpy snow drift. The flat side is the bottom edge: place it so the flat
 * side touches the panel's exposed edge, rotate it for vertical panels, and
 * the lumps point away from the panel.
 *
 * `amount` runs the settling animation: 0 is a bare edge, 1 a full drift.
 */
Item {
    id: root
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

            const gradient = ctx.createLinearGradient(0, h - usable, 0, h);
            gradient.addColorStop(0, root.snowColor);
            gradient.addColorStop(1, root.shadeColor);
            ctx.fillStyle = gradient;

            // Uneven lumps so the drift reads as wind-blown snow rather than
            // a rounded bar. The last lump is lower, like a melting tail.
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
            let seed = 11;
            const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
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
}
