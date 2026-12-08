import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true
    readonly property var networkOptions: Config.options.networking

    function vpnConnect(uuid) {
        if (Vpn.available && uuid) Vpn.connectTo(uuid);
    }

    function hotspotToggle() {
        Hotspot.toggle();
    }

    function openChild(id) {
        GlobalStates.openSettingsAt(id, "", "", "");
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "public"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Network & internet")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigRow {
                    StyledText { text: Translation.tr("Connection") }
                    StyledText {
                        text: Network.networkName || (Network.ethernet ? Translation.tr("Ethernet") : Translation.tr("Not connected"))
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    StyledText { text: Translation.tr("IP address") }
                    StyledText {
                        text: Network.ipAddress || "—"
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Wi-Fi manages saved networks; advanced connection profiles are not available here")
                        color: Appearance.m3colors.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }
                }
                ConfigRow {
                    StyledText { text: Translation.tr("Wi-Fi") }
                    StyledText {
                        text: Network.wifiStatus === "connected"
                            ? Translation.tr("Connected")
                            : Network.wifiEnabled ? Translation.tr("Available") : Translation.tr("Off")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Manage Wi-Fi networks…")
                    buttonIcon: "wifi"
                    onClicked: page.openChild("wifi")
                }
                ConfigRow {
                    StyledText { text: Translation.tr("Bluetooth") }
                    StyledText {
                        text: !BluetoothStatus.available
                            ? Translation.tr("Unavailable")
                            : BluetoothStatus.enabled ? Translation.tr("On") : Translation.tr("Off")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Manage Bluetooth devices…")
                    buttonIcon: "bluetooth"
                    onClicked: page.openChild("bluetooth")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Remote access (VNC)")
                    buttonIcon: "link"
                    onClicked: page.openChild("vnc")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Cast")
                    buttonIcon: "devices"
                    onClicked: page.openChild("cast")
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Projection")
                    buttonIcon: "devices"
                    visible: SettingsPages.byId("projection") !== null
                    onClicked: page.openChild("projection")
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    text: Translation.tr("Network user agent")
                    value: Config.options.networking.userAgent
                    onValueChanged: Config.options.networking.userAgent = value
                }
            }
        }
        ContentSection {
            icon: "vpn_key"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("VPN")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSwitch {
                    buttonIcon: "vpn_key"
                    text: Translation.tr("Connect")
                    checked: Vpn.connected
                    enabled: Vpn.available && !Vpn.busy
                    onCheckedChanged: Vpn.toggle()
                }
                Repeater {
                    model: Vpn.profiles
                    RippleButton {
                        Layout.fillWidth: true
                        required property var modelData
                        buttonText: modelData.name || modelData.uuid
                        buttonIcon: "public"
                        onClicked: page.vpnConnect(modelData.uuid)
                    }
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Import VPN configuration…")
                    buttonIcon: "content_copy"
                    enabled: Vpn.available && !Vpn.busy
                    onClicked: Vpn.pickAndImport()
                }
            }
        }
        ContentSection {
            icon: "router"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Hotspot")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSwitch {
                    buttonIcon: "router"
                    text: Translation.tr("Start hotspot")
                    checked: Hotspot.active
                    enabled: Hotspot.supported && !Hotspot.busy
                    onCheckedChanged: page.hotspotToggle()
                }
                ConfigRow {
                    StyledText { text: Translation.tr("Clients") }
                    StyledText {
                        text: Hotspot.clients
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
            }
        }
        ContentSection {
            icon: "cell_tower"
            shape: MaterialShape.Shape.PixelCircle
            title: Translation.tr("User agent")

            MaterialTextArea {
                Layout.fillWidth: true
                placeholderText: Translation.tr("User agent (for services that require it)")
                text: networkOptions.userAgent
                wrapMode: TextEdit.Wrap
                onTextChanged: {
                    networkOptions.userAgent = text;
                }
            }
        }
    }
}
