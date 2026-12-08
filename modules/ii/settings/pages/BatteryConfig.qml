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
 * Read-only live battery information from UPower (through the Battery
 * singleton) plus a shortcut to the existing power thresholds. Shown only
 * when the machine actually reports a laptop battery.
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

    readonly property var batterySectionItem: batterySection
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
                    spacing: 14

                    MaterialShapeWrappedMaterialSymbol {
                        wrappedShape: MaterialShape.Shape.Circle
                        padding: 14
                        iconSize: 28
                        text: Battery.isCharging ? "battery_charging_full" : "battery_android_full"
                        color: Battery.isLow
                            ? Appearance.colors.colErrorContainer
                            : Appearance.colors.colPrimaryContainer
                        colSymbol: Battery.isLow
                            ? Appearance.colors.colError
                            : Appearance.colors.colPrimary
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            id: percentageLabel
                            text: page.percentageText
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.huge
                            font.weight: Font.Bold
                        }
                        StyledText {
                            id: stateLabel
                            text: page.stateText
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }

                    ColumnLayout {
                        spacing: 2
                        StyledText {
                            Layout.alignment: Qt.AlignRight
                            text: page.available
                                ? page.formatTime(Battery.isCharging ? Battery.timeToFull : Battery.timeToEmpty)
                                : "—"
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.Medium
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignRight
                            text: Battery.isCharging
                                ? Translation.tr("Until full")
                                : Translation.tr("Remaining")
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.smaller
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
                    id: rateCard
                    Layout.fillWidth: true
                    cardWidth: 200
                    label: Battery.isCharging
                        ? Translation.tr("Charge rate")
                        : Translation.tr("Draw")
                    iconText: "bolt"
                    iconShape: MaterialShape.Shape.Pentagon
                    value: Math.min(Math.abs(Battery.energyRate) / 60, 1.0)
                    valueText: `${Math.abs(Battery.energyRate).toFixed(1)} W`
                    sublabel: Battery.isCharging
                        ? Translation.tr("Plugged in")
                        : Translation.tr("On battery")
                }
            }
        }

        ContentSection {
            icon: "tune"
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
}
