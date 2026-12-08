import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Dynamic 4th-level Settings pane.
 *
 * The Wi-Fi/Bluetooth pages put a settings button on every connection/device
 * row; GlobalStates.settingsDetail carries that record here. The sidebar shows
 * this pane as a child of the matching Wi-Fi or Bluetooth page, so the whole
 * path is Connectivity → Network → Wi-Fi/Bluetooth → <record>.
 */
ContentPage {
    id: page
    forceWidth: true
    bottomContentPadding: 15

    readonly property var detail: GlobalStates.settingsDetail
    readonly property bool isWifi: (detail?.kind ?? "") === "wifi"
    readonly property string key: detail?.key ?? ""
    readonly property string title: detail?.title ?? ""

    readonly property var wifiNetwork: {
        if (!page.isWifi) return null;
        return (Network.wifiNetworks ?? []).find(ap => ap.ssid === page.key) ?? null;
    }
    readonly property var bluetoothDevice: {
        if (page.isWifi) return null;
        return (BluetoothStatus.friendlyDeviceList ?? []).find(device => device.address === page.key) ?? null;
    }

    function goBack() {
        GlobalStates.openSettingsAt(page.isWifi ? "wifi" : "bluetooth", "", "", "");
    }

    function connectWifi() {
        if (page.wifiNetwork) Network.connectToWifiNetwork(page.wifiNetwork);
    }

    function disconnectWifi() {
        if (page.isWifi && page.key !== "") Network.disconnectWifiNetwork(page.key);
    }

    function forgetWifi() {
        if (page.isWifi && page.key !== "") {
            Network.forgetWifiNetwork(page.key);
            page.goBack();
        }
    }

    function pairDevice() {
        if (page.bluetoothDevice) BluetoothStatus.runAction("pair", page.bluetoothDevice.address);
    }

    function connectDevice() {
        if (page.bluetoothDevice) BluetoothStatus.runAction("connect", page.bluetoothDevice.address);
    }

    function disconnectDevice() {
        if (page.bluetoothDevice) BluetoothStatus.runAction("disconnect", page.bluetoothDevice.address);
    }

    function forgetDevice() {
        if (page.bluetoothDevice) {
            BluetoothStatus.runAction("forget", page.bluetoothDevice.address);
            page.goBack();
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20

        ContentSection {
            icon: page.isWifi ? "wifi" : "bluetooth"
            shape: MaterialShape.Shape.Ghostish
            title: page.title

            GroupedList {
                ConfigRow {
                    StyledText { text: Translation.tr("Type") }
                    StyledText {
                        text: page.isWifi ? Translation.tr("Wi-Fi network") : Translation.tr("Bluetooth device")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: page.isWifi
                    StyledText { text: Translation.tr("Status") }
                    StyledText {
                        text: page.wifiNetwork?.active ?? false
                            ? Translation.tr("Connected")
                            : Translation.tr("Not connected")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: page.isWifi
                    StyledText { text: Translation.tr("Security") }
                    StyledText {
                        text: (page.wifiNetwork?.security ?? "") !== ""
                            ? page.wifiNetwork.security
                            : Translation.tr("Open")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: page.isWifi
                    StyledText { text: Translation.tr("Signal") }
                    StyledText {
                        text: (page.wifiNetwork?.strength ?? 0) + "%"
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: page.isWifi
                    StyledText { text: Translation.tr("Saved") }
                    StyledText {
                        text: Network.isWifiSaved(page.key)
                            ? Translation.tr("Yes")
                            : Translation.tr("No")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: !page.isWifi
                    StyledText { text: Translation.tr("Address") }
                    StyledText {
                        text: page.bluetoothDevice?.address ?? page.key
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: !page.isWifi
                    StyledText { text: Translation.tr("Paired") }
                    StyledText {
                        text: page.bluetoothDevice?.paired ?? false
                            ? Translation.tr("Yes")
                            : Translation.tr("No")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: !page.isWifi
                    StyledText { text: Translation.tr("Connected") }
                    StyledText {
                        text: page.bluetoothDevice?.connected ?? false
                            ? Translation.tr("Yes")
                            : Translation.tr("No")
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
                ConfigRow {
                    visible: !page.isWifi && (page.bluetoothDevice?.batteryAvailable ?? false)
                    StyledText { text: Translation.tr("Battery") }
                    StyledText {
                        text: Math.round(Number(page.bluetoothDevice?.battery ?? 0) * 100) + "%"
                        color: Appearance.m3colors.m3onSurfaceVariant
                    }
                }
            }
        }

        ContentSection {
            icon: "tune"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Manage")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                // Wi-Fi password. The service exposes `askingPassword` on the
                // access point after a secured connect attempt.
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: page.isWifi && (page.wifiNetwork?.askingPassword ?? false)
                    MaterialTextField {
                        id: passwordField
                        Layout.fillWidth: true
                        placeholderText: Translation.tr("Password")
                        echoMode: TextInput.Password
                        inputMethodHints: Qt.ImhSensitiveData
                        onAccepted: Network.changePassword(page.wifiNetwork, passwordField.text)
                    }
                    RippleButton {
                        Layout.fillWidth: true
                        buttonText: Translation.tr("Connect with password")
                        buttonIcon: "password"
                        onClicked: Network.changePassword(page.wifiNetwork, passwordField.text)
                    }
                }

                RippleButton {
                    Layout.fillWidth: true
                    visible: page.isWifi && !(page.wifiNetwork?.active ?? false)
                    buttonText: Translation.tr("Connect")
                    buttonIcon: "link"
                    onClicked: page.connectWifi()
                }
                RippleButton {
                    Layout.fillWidth: true
                    visible: page.isWifi && (page.wifiNetwork?.active ?? false)
                    buttonText: Translation.tr("Disconnect")
                    buttonIcon: "link_off"
                    onClicked: page.disconnectWifi()
                }
                RippleButton {
                    Layout.fillWidth: true
                    visible: page.isWifi && Network.isWifiSaved(page.key)
                    buttonText: Translation.tr("Forget network")
                    buttonIcon: "delete"
                    onClicked: page.forgetWifi()
                }
                RippleButton {
                    Layout.fillWidth: true
                    visible: page.isWifi && (page.wifiNetwork?.active ?? false)
                    buttonText: Translation.tr("Open network portal")
                    buttonIcon: "open_in_new"
                    onClicked: Network.openPublicWifiPortal()
                }

                RippleButton {
                    Layout.fillWidth: true
                    visible: !page.isWifi && !(page.bluetoothDevice?.connected ?? false)
                    buttonText: Translation.tr("Connect")
                    buttonIcon: "link"
                    enabled: BluetoothStatus.enabled
                    onClicked: page.connectDevice()
                }
                RippleButton {
                    Layout.fillWidth: true
                    visible: !page.isWifi && !(page.bluetoothDevice?.paired ?? false)
                    buttonText: Translation.tr("Pair")
                    buttonIcon: "add_link"
                    enabled: BluetoothStatus.enabled
                    onClicked: page.pairDevice()
                }
                RippleButton {
                    Layout.fillWidth: true
                    visible: !page.isWifi && (page.bluetoothDevice?.connected ?? false)
                    buttonText: Translation.tr("Disconnect")
                    buttonIcon: "link_off"
                    onClicked: page.disconnectDevice()
                }
                RippleButton {
                    Layout.fillWidth: true
                    visible: !page.isWifi && (page.bluetoothDevice?.paired ?? false)
                    buttonText: Translation.tr("Forget device")
                    buttonIcon: "delete"
                    onClicked: page.forgetDevice()
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: !page.isWifi && BluetoothStatus.lastActionError !== ""
                    text: BluetoothStatus.lastActionError
                    color: Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.small
                    wrapMode: Text.WordWrap
                }

                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Back")
                    buttonIcon: "arrow_back"
                    onClicked: page.goBack()
                }
            }
        }
    }
}
