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
        return history.slice(start);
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
                    Layout.preferredHeight: 118
                    property color lineColor: Battery.isLow
                        ? Appearance.colors.colError
                        : Appearance.colors.colPrimary

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        const points = page.chartPoints;
                        if (points.length < 2) return;

                        const padX = 4;
                        const padY = 10;
                        const w = Math.max(1, width - padX * 2);
                        const h = Math.max(1, height - padY * 2);
                        let minValue = 1;
                        let maxValue = 0;
                        for (let i = 0; i < points.length; i++) {
                            minValue = Math.min(minValue, points[i].p);
                            maxValue = Math.max(maxValue, points[i].p);
                        }
                        const minP = Math.max(0, minValue - 0.02);
                        const maxP = Math.min(1, maxValue + 0.02);
                        const span = Math.max(0.02, maxP - minP);

                        ctx.lineWidth = 3;
                        ctx.strokeStyle = usageChart.lineColor;
                        ctx.lineJoin = "round";
                        ctx.lineCap = "round";
                        ctx.beginPath();
                        for (let i = 0; i < points.length; i++) {
                            const x = padX + (i / (points.length - 1)) * w;
                            const y = padY + (1 - (points[i].p - minP) / span) * h;
                            if (i === 0) ctx.moveTo(x, y);
                            else ctx.lineTo(x, y);
                        }
                        ctx.stroke();

                        const grad = ctx.createLinearGradient(0, padY, 0, padY + h);
                        grad.addColorStop(0, ColorUtils.transparentize(usageChart.lineColor, 0.65));
                        grad.addColorStop(1, ColorUtils.transparentize(usageChart.lineColor, 1));
                        ctx.lineTo(padX + w, padY + h);
                        ctx.lineTo(padX, padY + h);
                        ctx.closePath();
                        ctx.fillStyle = grad;
                        ctx.fill();
                    }

                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()

                    Connections {
                        target: Battery
                        function onHistoryChanged() { usageChart.requestPaint(); }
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
