import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Hotspot (AP) pane.
 *
 * The service is the existing aic-hotspot helper; this page is the Android-
 * style, inline Settings surface for it: power, live status, AP configuration
 * and the connected-client list. It is registered as a child of Network &
 * internet so it appears in the Connectivity tree.
 */
ContentPage {
    id: page
    forceWidth: true
    bottomContentPadding: 15

    readonly property var hotspotSectionItem: hotspotSection
    readonly property var statusSectionItem: statusSection
    readonly property var configSectionItem: configSection
    readonly property var clientSectionItem: clientSection
    readonly property var enabledSwitchItem: enabledSwitch
    readonly property var ssidFieldItem: ssidField
    readonly property var passphraseFieldItem: passphraseField
    readonly property var bandSelectorItem: bandSelector
    readonly property var channelSpinItem: channelSpin

    // 0 = auto (follow the station), 1..14 = 2.4 GHz, >=36 = 5 GHz.
    readonly property string band: Config.options.hotspot.channel === 0
        ? "auto"
        : Config.options.hotspot.channel <= 14 ? "2.4" : "5"

    function startHotspot() {
        if (!Hotspot.active && !Hotspot.busy) Hotspot.start();
    }

    function stopHotspot() {
        if (Hotspot.active && !Hotspot.busy) Hotspot.stop();
    }

    function toggleHotspot() {
        if (!Hotspot.busy) Hotspot.toggle();
    }

    function selectBand(value) {
        if (value === "auto") Config.options.hotspot.channel = 0;
        else if (value === "2.4") Config.options.hotspot.channel = 6;
        else Config.options.hotspot.channel = 48;
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20

        ContentSection {
            id: hotspotSection
            icon: "wifi_tethering"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Hotspot (AP)")

            GroupedList {
                ConfigSwitch {
                    id: enabledSwitch
                    buttonIcon: "wifi_tethering"
                    text: Translation.tr("Enable hotspot")
                    checked: Hotspot.active
                    enabled: Hotspot.supported && !Hotspot.busy
                    onUserToggled: value => {
                        checked = Qt.binding(() => Hotspot.active)
                        if (value && !Hotspot.active) Hotspot.start();
                        else if (!value && Hotspot.active) Hotspot.stop();
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    visible: !Hotspot.supported
                    text: Translation.tr("The Wi-Fi adapter cannot run a second AP interface.")
                    color: Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.small
                    wrapMode: Text.WordWrap
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    visible: Hotspot.error !== ""
                    text: Hotspot.error
                    color: Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.small
                    wrapMode: Text.WordWrap
                }
            }
        }

        ContentSection {
            id: statusSection
            icon: "monitor_heart"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Status")

            GroupedList {
                ConfigRow {
                    StyledText { text: Translation.tr("State") }
                    StyledText {
                        text: Hotspot.busy
                            ? Translation.tr("Working…")
                            : Hotspot.active ? Translation.tr("Running") : Translation.tr("Off")
                        color: Hotspot.active
                            ? Appearance.colors.colPrimary
                            : Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: Hotspot.active
                    StyledText { text: Translation.tr("Network name") }
                    StyledText {
                        text: Hotspot.ssid !== "" ? Hotspot.ssid : "—"
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: Hotspot.active
                    StyledText { text: Translation.tr("Channel") }
                    StyledText {
                        text: Hotspot.channel > 0
                            ? `${Hotspot.channel} · ${Hotspot.freq} MHz`
                            : Translation.tr("Auto")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: Hotspot.active && Hotspot.ip !== ""
                    StyledText { text: Translation.tr("IP address") }
                    StyledText {
                        text: Hotspot.ip
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: Hotspot.active && Hotspot.uplink !== ""
                    StyledText { text: Translation.tr("Uplink") }
                    StyledText {
                        text: Hotspot.uplink
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: Hotspot.active
                    StyledText { text: Translation.tr("Clients") }
                    StyledText {
                        text: String(HotspotUtils.toArray(Hotspot.clients).length)
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }

                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Refresh status")
                    buttonIcon: "refresh"
                    enabled: !Hotspot.busy
                    onClicked: Hotspot.refresh()
                }
            }
        }

        ContentSection {
            id: configSection
            icon: "settings_input_antenna"
            shape: MaterialShape.Shape.PixelCircle
            title: Translation.tr("Configuration")

            GroupedList {
                MaterialTextField {
                    id: ssidField
                    Layout.fillWidth: true
                    Layout.margins: 8
                    placeholderText: Translation.tr("Network name (SSID)")
                    text: Config.options.hotspot.ssid
                    onTextChanged: Config.options.hotspot.ssid = text
                }
                MaterialTextField {
                    id: passphraseField
                    Layout.fillWidth: true
                    Layout.margins: 8
                    placeholderText: Translation.tr("Password (8–63 characters)")
                    text: Config.options.hotspot.passphrase
                    echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhSensitiveData
                    onTextChanged: Config.options.hotspot.passphrase = text
                }
                ConfigSelectionArray {
                    id: bandSelector
                    text: Translation.tr("Band")
                    icon: "cell_tower"
                    currentValue: page.band
                    options: [
                        { displayName: Translation.tr("Auto"), icon: "autorenew", value: "auto" },
                        { displayName: "2.4 GHz", icon: "signal_cellular_alt", value: "2.4" },
                        { displayName: "5 GHz", icon: "signal_cellular_4_bar", value: "5" }
                    ]
                    onSelected: value => page.selectBand(value)
                }
                ConfigSpinBox {
                    id: channelSpin
                    visible: page.band !== "auto"
                    icon: "settings_input_antenna"
                    text: page.band === "2.4"
                        ? Translation.tr("Channel · 2.4 GHz")
                        : Translation.tr("Channel · 5 GHz")
                    value: Config.options.hotspot.channel
                    from: page.band === "2.4" ? 1 : 36
                    to: page.band === "2.4" ? 14 : 165
                    stepSize: 1
                    onValueModified: Config.options.hotspot.channel = value
                }
                ConfigSwitch {
                    buttonIcon: "notifications"
                    text: Translation.tr("Notify when a client connects or disconnects")
                    checked: Config.options.hotspot.notifyClientChanges
                    onCheckedChanged: Config.options.hotspot.notifyClientChanges = checked
                }
            }
        }

        ContentSection {
            id: clientSection
            icon: "devices"
            shape: MaterialShape.Shape.Clover4Leaf
            title: Translation.tr("Connected clients")
            visible: Hotspot.active

            GroupedList {
                StyledText {
                    Layout.fillWidth: true
                    Layout.margins: 8
                    visible: HotspotUtils.toArray(Hotspot.clients).length === 0
                    text: Translation.tr("No clients connected")
                    color: Appearance.m3colors.m3onSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }
                Repeater {
                    model: Hotspot.clients
                    ConfigRow {
                        StyledText {
                            Layout.fillWidth: true
                            text: HotspotUtils.clientLabel(modelData)
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.normal
                            elide: Text.ElideRight
                        }
                        StyledText {
                            text: modelData?.ip ?? ""
                            color: Appearance.m3colors.m3onSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                        }
                    }
                }
            }
        }
    }
}
