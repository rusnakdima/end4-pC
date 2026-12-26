import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Battery pane.
 *
 * Android-style live battery screen: charge ring, usage graph, time/rate
 * summary and the full UPower detail block. Everything comes through the
 * Battery singleton; no external settings app is involved.
 */
ContentPage {
    id: page
    forceWidth: true

    readonly property bool available: Battery.available
    readonly property string percentageText: Math.round(Battery.percentage * 100) + "%"
    readonly property bool healthKnown: Battery.health > 0
    readonly property string stateText: {
        if (!page.available) return Translation.tr("No battery detected");
        if (Battery.chargeState === 4) return Translation.tr("Fully charged");
        if (Battery.isCharging) return Translation.tr("Charging");
        if (Battery.isPluggedIn) return Translation.tr("Plugged in");
        return Translation.tr("On battery");
    }
    readonly property string technologyText: {
        switch (Battery.technology) {
        case 1: return Translation.tr("Lithium ion");
        case 2: return Translation.tr("Lithium polymer");
        case 3: return Translation.tr("Lithium iron phosphate");
        case 4: return Translation.tr("Lead acid");
        case 5: return Translation.tr("Nickel cadmium");
        case 6: return Translation.tr("Nickel metal hydride");
        default: return "—";
        }
    }
    readonly property var chartPoints: {
        const history = Battery.history ?? [];
        const start = Math.max(0, history.length - 180);
        const points = [];
        for (let i = start; i < history.length; ++i) {
            // If the system clock went back, newer readings supersede the overlap.
            while (points.length && points[points.length - 1].t >= history[i].t) points.pop();
            points.push(history[i]);
        }
        return points;
    }
    readonly property bool chartReady: page.chartPoints.length >= 2
    readonly property real usagePercent: {
        const points = page.chartPoints;
        if (points.length < 2) return 0;
        return (points[points.length - 1].p - points[0].p) * 100;
    }
    readonly property string usageSpanText: {
        const points = page.chartPoints;
        if (points.length < 2) return Translation.tr("Collecting usage data…");
        return page.formatDuration(points[points.length - 1].t - points[0].t);
    }

    readonly property var batterySectionItem: batterySection
    readonly property var usageSectionItem: usageSection
    readonly property var usageChartItem: usageChart
    readonly property var detailsSectionItem: detailsSection
    readonly property var healthSectionItem: healthSection
    readonly property var percentageLabelItem: percentageLabel
    readonly property var stateLabelItem: stateLabel
    readonly property var progressItem: progress
    readonly property var healthCardItem: healthCard
    readonly property var rateCardItem: rateCard

    function formatTime(seconds) {
        if (!Number.isFinite(Number(seconds)) || seconds <= 0) return "—";
        const h = Math.floor(seconds / 3600);
        const m = Math.floor((seconds % 3600) / 60);
        return h > 0 ? `${h}h ${m}m` : `${m}m`;
    }

    function formatDuration(ms) {
        const minutes = Math.max(0, Math.round(ms / 60000));
        const h = Math.floor(minutes / 60);
        const m = minutes % 60;
        return h > 0 ? `${h}h ${m}m` : `${m}m`;
    }

    function formatEnergy(value) {
        return Number(value) > 0 ? `${Number(value).toFixed(1)} Wh` : "—";
    }

    function goToPowerSettings() {
        GlobalStates.openSettingsAt("power-battery", "", "", "");
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20

        ContentSection {
            id: batterySection
            icon: "battery_android_full"
            shape: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("Battery")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 20

                    Item {
                        implicitWidth: 132
                        implicitHeight: 132

                        CircularProgress {
                            anchors.fill: parent
                            implicitSize: 132
                            lineWidth: 10
                            value: Math.max(0, Math.min(1, Battery.percentage))
                            colPrimary: Battery.isLow
                                ? Appearance.colors.colError
                                : Battery.isCharging
                                    ? Appearance.colors.colTertiary
                                    : Appearance.colors.colPrimary
                            colSecondary: Appearance.colors.colSurfaceContainerHighest
                        }

                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 0

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: page.percentageText
                                color: Appearance.colors.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.huge
                                font.weight: Font.Bold
                            }
                            MaterialSymbol {
                                Layout.alignment: Qt.AlignHCenter
                                visible: Battery.isCharging
                                text: "bolt"
                                iconSize: Appearance.font.pixelSize.large
                                color: Appearance.colors.colTertiary
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        StyledText {
                            text: page.available ? Translation.tr("Battery") : Translation.tr("No battery")
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                            font.weight: Font.Medium
                        }
                        StyledText {
                            id: percentageLabel
                            text: page.percentageText
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.hugeass
                            font.weight: Font.Bold
                        }
                        StyledText {
                            id: stateLabel
                            text: page.stateText
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: page.available
                                ? (Battery.isCharging
                                    ? Translation.tr("%1 until full").arg(page.formatTime(Battery.timeToFull))
                                    : Translation.tr("%1 remaining").arg(page.formatTime(Battery.timeToEmpty)))
                                : Translation.tr("UPower did not report a laptop battery on this machine.")
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            wrapMode: Text.Wrap
                        }
                    }
                }

                StyledProgressBar {
                    id: progress
                    Layout.fillWidth: true
                    value: Math.max(0, Math.min(1, Battery.percentage))
                    valueBarWidth: width
                    valueBarHeight: 10
                    highlightColor: Battery.isLow
                        ? Appearance.colors.colError
                        : Battery.isCharging
                            ? Appearance.colors.colTertiary
                            : Appearance.colors.colPrimary
                }
            }
        }

        ContentSection {
            id: usageSection
            icon: "monitoring"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Battery usage")
            visible: page.available

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10

                Canvas {
                    id: usageChart
                    Layout.fillWidth: true
                    Layout.preferredHeight: 108 + (page.chartReady ? timeAxis.height : 10)
                    property color lineColor: Battery.isLow
                        ? Appearance.colors.colError
                        : Appearance.colors.colPrimary
                    readonly property real padX: 4
                    readonly property real padY: 10
                    readonly property real plotWidth: Math.max(1, width - 2 * padX)
                    readonly property real startTime: page.chartReady ? page.chartPoints[0].t : 0
                    readonly property real endTime: page.chartReady ? page.chartPoints[page.chartPoints.length - 1].t : 0
                    readonly property real duration: Math.max(1, endTime - startTime)
                    readonly property string timeFormat: StringUtils.removeSecondsFromFormat(DateTime.timeFormat)
                    readonly property var chargeRange: {
                        if (!page.chartReady) return { min: 0, span: 1 };
                        const charges = page.chartPoints.map(point => point.p);
                        const min = Math.max(0, Math.min(...charges) - 0.02);
                        const max = Math.min(1, Math.max(...charges) + 0.02);
                        return { min, span: Math.max(0.02, max - min) };
                    }

                    // Readings can be farther apart than a minute after suspend.
                    function xForTime(t) {
                        return padX + (t - startTime) / duration * plotWidth;
                    }

                    function yForCharge(p) {
                        return timeAxis.y - (p - chargeRange.min) / chargeRange.span * (timeAxis.y - padY);
                    }

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        if (!page.chartReady) return;
                        const points = page.chartPoints;

                        ctx.lineWidth = 3;
                        ctx.strokeStyle = usageChart.lineColor;
                        ctx.lineJoin = "round";
                        ctx.lineCap = "round";
                        ctx.beginPath();
                        for (let i = 0; i < points.length; i++) {
                            const x = xForTime(points[i].t);
                            const y = yForCharge(points[i].p);
                            if (i === 0) ctx.moveTo(x, y);
                            else ctx.lineTo(x, y);
                        }
                        ctx.stroke();

                        const grad = ctx.createLinearGradient(0, padY, 0, timeAxis.y);
                        grad.addColorStop(0, ColorUtils.transparentize(usageChart.lineColor, 0.65));
                        grad.addColorStop(1, ColorUtils.transparentize(usageChart.lineColor, 1));
                        ctx.lineTo(padX + plotWidth, timeAxis.y);
                        ctx.lineTo(padX, timeAxis.y);
                        ctx.closePath();
                        ctx.fillStyle = grad;
                        ctx.fill();
                    }

                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    onLineColorChanged: requestPaint()

                    Connections {
                        target: Battery
                        function onHistoryChanged() { usageChart.requestPaint(); }
                    }

                    Item {
                        id: timeAxis
                        objectName: "batteryTimeAxis"
                        visible: page.chartReady
                        width: parent.width
                        height: Appearance.font.pixelSize.smaller + 13
                        anchors.bottom: parent.bottom

                        readonly property var tickTimes: {
                            if (!page.chartReady) return [];
                            const start = usageChart.startTime;
                            const end = usageChart.endTime;
                            const hour = 3600000;
                            // Reserve room for the clock label, including AM/PM.
                            const gap = usageChart.duration * (8 * Appearance.font.pixelSize.smaller) / usageChart.plotWidth;
                            if (gap > usageChart.duration / 2) return [end];
                            if (usageChart.duration < hour) return [start, end];

                            const first = new Date(start);
                            first.setMinutes(0, 0, 0);
                            const firstHour = first.getTime() < start ? first.getTime() + hour : start;
                            const step = Math.max(1, Math.ceil(gap / hour)) * hour;
                            const ticks = [];
                            if (firstHour - start >= gap) ticks.push(start);
                            for (let t = firstHour; t <= end; t += step) ticks.push(t);
                            if (end - ticks[ticks.length - 1] >= gap) ticks.push(end);
                            return ticks;
                        }

                        Rectangle {
                            x: usageChart.padX
                            width: usageChart.plotWidth
                            height: 1
                            color: Appearance.colors.colOutlineVariant
                        }

                        Repeater {
                            model: timeAxis.tickTimes
                            delegate: StyledText {
                                required property real modelData
                                readonly property real tickX: usageChart.xForTime(modelData)
                                x: Math.max(0, Math.min(tickX - width / 2, timeAxis.width - width))
                                y: 7
                                text: Qt.formatTime(new Date(modelData), usageChart.timeFormat)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colOnSurfaceVariant

                                Rectangle {
                                    x: Math.round(parent.tickX - parent.x)
                                    y: -7
                                    width: 1
                                    height: 4
                                    color: Appearance.colors.colOutline
                                }
                            }
                        }
                    }

                    HoverHandler {
                        id: chartHover
                        enabled: page.chartReady
                    }

                    Item {
                        id: marker
                        width: parent.width
                        height: timeAxis.y
                        visible: page.chartReady && chartHover.hovered && chartHover.point.position.y < timeAxis.y
                        readonly property real cursorX: Math.max(usageChart.padX,
                            Math.min(width - usageChart.padX, chartHover.point.position.x))
                        readonly property real time: usageChart.startTime
                            + (cursorX - usageChart.padX) / usageChart.plotWidth * usageChart.duration
                        readonly property real charge: {
                            if (!visible) return 0;
                            // Interpolate the same straight segment as the Canvas, even with only two readings.
                            const points = page.chartPoints;
                            let i = 1;
                            while (i < points.length - 1 && points[i].t < time) ++i;
                            const a = points[i - 1], b = points[i];
                            return a.p + (b.p - a.p) * (time - a.t) / Math.max(1, b.t - a.t);
                        }

                        Rectangle {
                            objectName: "batteryTimeGuide"
                            x: marker.cursorX - width / 2
                            width: 1
                            height: parent.height
                            color: usageChart.lineColor
                            opacity: 0.7
                        }

                        Rectangle {
                            id: dot
                            objectName: "batteryTimeDot"
                            x: marker.cursorX - width / 2
                            y: usageChart.yForCharge(marker.charge) - height / 2
                            width: 8
                            height: width
                            radius: width / 2
                            color: usageChart.lineColor
                            border.width: 1
                            border.color: Battery.isLow ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
                        }

                        StyledToolTipContent {
                            objectName: "batteryTimeReadout"
                            shown: marker.visible
                            x: Math.max(0, Math.min(marker.cursorX - width / 2, marker.width - width))
                            y: dot.y >= height + 6 ? dot.y - height - 6 : dot.y + dot.height + 6
                            text: Qt.formatTime(new Date(marker.time), usageChart.timeFormat)
                                + " · " + Math.round(marker.charge * 100) + "%"
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: !page.chartReady
                    text: Translation.tr("Collecting usage data… leave Settings open for a minute.")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    ResourceCard {
                        id: rateCard
                        Layout.fillWidth: true
                        cardWidth: 190
                        label: Battery.isCharging
                            ? Translation.tr("Charge rate")
                            : Translation.tr("Usage rate")
                        iconText: Battery.isCharging ? "bolt" : "trending_down"
                        iconShape: MaterialShape.Shape.Pentagon
                        value: Math.min(Math.abs(Battery.energyRate) / 60, 1.0)
                        valueText: `${Math.abs(Battery.energyRate).toFixed(1)} W`
                        sublabel: Battery.isCharging
                            ? Translation.tr("Plugged in")
                            : Translation.tr("On battery")
                    }

                    ResourceCard {
                        Layout.fillWidth: true
                        cardWidth: 190
                        label: Translation.tr("Change")
                        iconText: page.usagePercent <= 0 ? "battery_android_full" : "battery_android_4"
                        iconShape: MaterialShape.Shape.Clover4Leaf
                        value: Math.min(Math.abs(page.usagePercent) / 100, 1.0)
                        valueText: `${page.usagePercent >= 0 ? "+" : ""}${Math.round(page.usagePercent)}%`
                        sublabel: page.usageSpanText
                    }
                }
            }
        }

        ContentSection {
            id: detailsSection
            icon: "tune"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Battery details")
            visible: page.available

            GroupedList {
                InfoRow {
                    icon: "category"
                    label: Translation.tr("Technology")
                    value: page.technologyText
                }
                InfoRow {
                    icon: "bolt"
                    label: Translation.tr("Energy")
                    value: `${page.formatEnergy(Battery.energy)} / ${page.formatEnergy(Battery.energyFull)}`
                }
                InfoRow {
                    icon: "battery_android_full"
                    label: Translation.tr("Design capacity")
                    value: page.formatEnergy(Battery.energyFullDesign)
                }
                InfoRow {
                    icon: "electric_bolt"
                    label: Translation.tr("Voltage")
                    value: Battery.voltage > 0 ? `${Number(Battery.voltage).toFixed(2)} V` : "—"
                }
                InfoRow {
                    icon: "device_thermostat"
                    label: Translation.tr("Temperature")
                    value: Battery.temperature > 0 ? `${Number(Battery.temperature).toFixed(1)} °C` : "—"
                }
                InfoRow {
                    icon: "memory"
                    label: Translation.tr("Model")
                    value: Battery.model !== "" ? Battery.model : "—"
                }
                InfoRow {
                    icon: "numbers"
                    label: Translation.tr("Serial")
                    value: Battery.serial !== "" ? Battery.serial : "—"
                }
                InfoRow {
                    icon: "business"
                    label: Translation.tr("Vendor")
                    value: Battery.vendor !== "" ? Battery.vendor : "—"
                }
            }
        }

        ContentSection {
            id: healthSection
            icon: "heart_check"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Battery health")
            visible: page.available

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ResourceCard {
                    id: healthCard
                    Layout.fillWidth: true
                    cardWidth: 200
                    label: Translation.tr("Health")
                    iconText: "heart_check"
                    iconShape: MaterialShape.Shape.Clover4Leaf
                    value: page.healthKnown ? Battery.health / 100 : 0
                    valueText: page.healthKnown ? "" : "—"
                    sublabel: Battery.chargeCycles > 0
                        ? `${Battery.chargeCycles} ${Translation.tr("cycles")}`
                        : Translation.tr("Cycles unavailable")
                }

                ResourceCard {
                    Layout.fillWidth: true
                    cardWidth: 200
                    label: Translation.tr("Capacity")
                    iconText: "battery_android_full"
                    iconShape: MaterialShape.Shape.Ghostish
                    value: Math.min(Math.max(Battery.capacity, 0), 1)
                    valueText: Battery.capacity > 0 ? `${Math.round(Battery.capacity * 100)}%` : "—"
                    sublabel: Translation.tr("Of design capacity")
                }
            }
        }

        ContentSection {
            icon: "settings"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Power settings")

            GroupedList {
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Low, critical and suspend thresholds")
                    buttonIcon: "battery_alert"
                    onClicked: page.goToPowerSettings()
                }
            }
        }
    }

    component InfoRow: RowLayout {
        id: info
        property string icon
        property string label
        property string value
        Layout.fillWidth: true
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignVCenter
            text: info.icon
            iconSize: 18
            color: Appearance.colors.colOnSurfaceVariant
        }
        StyledText {
            Layout.fillWidth: true
            text: info.label
            color: Appearance.colors.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.small
        }
        StyledText {
            Layout.alignment: Qt.AlignRight
            text: info.value
            color: Appearance.colors.colOnSurface
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }
}
