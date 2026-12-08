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
 * path is Connectivity → Network & internet → Wi-Fi/Bluetooth → <record>.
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
    readonly property bool wifiConnected: page.wifiNetwork?.active ?? false
    readonly property bool btConnected: page.bluetoothDevice?.connected ?? false
    readonly property bool btPaired: page.bluetoothDevice?.paired ?? false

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

        // ── Hero ─────────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: heroRow.implicitHeight + 36
            radius: Appearance.rounding.large
            color: Appearance.colors.colSurfaceCard
            border.width: 1
            border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)

            RowLayout {
                id: heroRow
                anchors {
                    fill: parent
                    margins: 18
                }
                spacing: 16

                MaterialShapeWrappedMaterialSymbol {
                    wrappedShape: MaterialShape.Shape.Circle
                    padding: 16
                    iconSize: 30
                    text: page.isWifi ? "wifi" : "bluetooth"
                    color: page.isWifi
                        ? Appearance.colors.colPrimaryContainer
                        : Appearance.colors.colTertiaryContainer
                    colSymbol: page.isWifi
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colTertiary
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    StyledText {
                        Layout.fillWidth: true
                        text: page.title
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    RowLayout {
                        spacing: 8

                        StatusPill {
                            label: page.isWifi
                                ? (page.wifiConnected ? Translation.tr("Connected") : Translation.tr("Not connected"))
                                : (page.btConnected ? Translation.tr("Connected")
                                    : page.btPaired ? Translation.tr("Paired") : Translation.tr("Available"))
                            active: page.isWifi ? page.wifiConnected : page.btConnected
                        }

                        StyledText {
                            text: page.isWifi
                                ? ((page.wifiNetwork?.security ?? "") !== ""
                                    ? page.wifiNetwork.security
                                    : Translation.tr("Open network"))
                                : (page.bluetoothDevice?.address ?? page.key)
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: Appearance.font.pixelSize.small
                            elide: Text.ElideRight
                        }
                    }
                }

                ColumnLayout {
                    spacing: 2

                    StyledText {
                        Layout.alignment: Qt.AlignRight
                        text: page.isWifi
                            ? ((page.wifiNetwork?.strength ?? 0) + "%")
                            : (page.bluetoothDevice?.batteryAvailable ?? false
                                ? Math.round(Number(page.bluetoothDevice?.battery ?? 0) * 100) + "%"
                                : "")
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.DemiBold
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignRight
                        text: page.isWifi
                            ? Translation.tr("Signal")
                            : ((page.bluetoothDevice?.batteryAvailable ?? false) ? Translation.tr("Battery") : "")
                        color: Appearance.colors.colOnSurfaceVariant
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                }
            }
        }

        // ── Details ──────────────────────────────────────────────────
        ContentSection {
            icon: "info"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Details")

            GroupedList {
                DetailRow {
                    icon: "category"
                    label: Translation.tr("Type")
                    value: page.isWifi ? Translation.tr("Wi-Fi network") : Translation.tr("Bluetooth device")
                }
                DetailRow {
                    visible: page.isWifi
                    icon: "signal_wifi_4_bar"
                    label: Translation.tr("Signal")
                    value: (page.wifiNetwork?.strength ?? 0) + "%"
                }
                DetailRow {
                    visible: page.isWifi
                    icon: "lock"
                    label: Translation.tr("Security")
                    value: (page.wifiNetwork?.security ?? "") !== ""
                        ? page.wifiNetwork.security
                        : Translation.tr("Open")
                }
                DetailRow {
                    visible: page.isWifi
                    icon: "bookmark"
                    label: Translation.tr("Saved")
                    value: Network.isWifiSaved(page.key) ? Translation.tr("Yes") : Translation.tr("No")
                }
                DetailRow {
                    visible: !page.isWifi
                    icon: "tag"
                    label: Translation.tr("Address")
                    value: page.bluetoothDevice?.address ?? page.key
                }
                DetailRow {
                    visible: !page.isWifi
                    icon: "link"
                    label: Translation.tr("Paired")
                    value: page.btPaired ? Translation.tr("Yes") : Translation.tr("No")
                }
                DetailRow {
                    visible: !page.isWifi && (page.bluetoothDevice?.batteryAvailable ?? false)
                    icon: "battery_android_full"
                    label: Translation.tr("Battery")
                    value: Math.round(Number(page.bluetoothDevice?.battery ?? 0) * 100) + "%"
                }
            }
        }

        // ── Actions ──────────────────────────────────────────────────
        ContentSection {
            icon: "tune"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Actions")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8

                // Wi-Fi password. The service exposes `askingPassword` on the
                // access point after a secured connect attempt.
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: page.isWifi && (page.wifiNetwork?.askingPassword ?? false)
                    spacing: 8

                    MaterialTextField {
                        id: passwordField
                        Layout.fillWidth: true
                        placeholderText: Translation.tr("Password")
                        echoMode: TextInput.Password
                        inputMethodHints: Qt.ImhSensitiveData
                        onAccepted: Network.changePassword(page.wifiNetwork, passwordField.text)
                    }
                    ActionButton {
                        actionIcon: "password"
                        label: Translation.tr("Connect with password")
                        tone: Appearance.colors.colPrimary
                        onTone: Appearance.colors.colOnPrimary
                        onClicked: Network.changePassword(page.wifiNetwork, passwordField.text)
                    }
                }

                ActionButton {
                    visible: page.isWifi && !page.wifiConnected
                    actionIcon: "link"
                    label: Translation.tr("Connect")
                    tone: Appearance.colors.colPrimary
                    onTone: Appearance.colors.colOnPrimary
                    onClicked: page.connectWifi()
                }
                ActionButton {
                    visible: page.isWifi && page.wifiConnected
                    actionIcon: "link_off"
                    label: Translation.tr("Disconnect")
                    tone: Appearance.colors.colSecondaryContainer
                    onTone: Appearance.colors.colOnSecondaryContainer
                    onClicked: page.disconnectWifi()
                }
                ActionButton {
                    visible: page.isWifi && Network.isWifiSaved(page.key)
                    actionIcon: "delete"
                    label: Translation.tr("Forget network")
                    tone: Appearance.colors.colErrorContainer
                    onTone: Appearance.colors.colOnErrorContainer
                    onClicked: page.forgetWifi()
                }
                ActionButton {
                    visible: page.isWifi && page.wifiConnected
                    actionIcon: "open_in_new"
                    label: Translation.tr("Open network portal")
                    tone: Appearance.colors.colSurfaceContainerHigh
                    onTone: Appearance.colors.colOnSurface
                    onClicked: Network.openPublicWifiPortal()
                }

                ActionButton {
                    visible: !page.isWifi && !page.btConnected
                    actionIcon: "link"
                    label: Translation.tr("Connect")
                    tone: Appearance.colors.colPrimary
                    onTone: Appearance.colors.colOnPrimary
                    enabled: BluetoothStatus.enabled
                    onClicked: page.connectDevice()
                }
                ActionButton {
                    visible: !page.isWifi && !page.btPaired
                    actionIcon: "add_link"
                    label: Translation.tr("Pair")
                    tone: Appearance.colors.colTertiaryContainer
                    onTone: Appearance.colors.colOnTertiaryContainer
                    enabled: BluetoothStatus.enabled
                    onClicked: page.pairDevice()
                }
                ActionButton {
                    visible: !page.isWifi && page.btConnected
                    actionIcon: "link_off"
                    label: Translation.tr("Disconnect")
                    tone: Appearance.colors.colSecondaryContainer
                    onTone: Appearance.colors.colOnSecondaryContainer
                    onClicked: page.disconnectDevice()
                }
                ActionButton {
                    visible: !page.isWifi && page.btPaired
                    actionIcon: "delete"
                    label: Translation.tr("Forget device")
                    tone: Appearance.colors.colErrorContainer
                    onTone: Appearance.colors.colOnErrorContainer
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

                ActionButton {
                    actionIcon: "arrow_back"
                    label: Translation.tr("Back")
                    tone: Appearance.colors.colSurfaceContainerHigh
                    onTone: Appearance.colors.colOnSurface
                    onClicked: page.goBack()
                }
            }
        }
    }

    component DetailRow: RowLayout {
        id: detailRow
        property string icon
        property string label
        property string value
        Layout.fillWidth: true
        spacing: 12

        MaterialSymbol {
            Layout.alignment: Qt.AlignVCenter
            text: detailRow.icon
            iconSize: 18
            color: Appearance.colors.colOnSurfaceVariant
        }
        StyledText {
            Layout.fillWidth: true
            text: detailRow.label
            color: Appearance.colors.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.small
        }
        StyledText {
            Layout.alignment: Qt.AlignRight
            text: detailRow.value
            color: Appearance.colors.colOnSurface
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }

    component ActionButton: RippleButton {
        id: action
        property string actionIcon
        property string label
        property color tone: Appearance.colors.colSurfaceContainerHigh
        property color onTone: Appearance.colors.colOnSurface
        Layout.fillWidth: true
        implicitHeight: 46
        buttonRadius: Appearance.rounding.normal
        colBackground: action.tone
        colBackgroundHover: ColorUtils.mix(action.tone, action.onTone, 0.08)
        colRipple: ColorUtils.transparentize(action.onTone, 0.8)
        contentItem: RowLayout {
            spacing: 12
            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: action.actionIcon
                iconSize: 20
                color: action.onTone
            }
            StyledText {
                Layout.fillWidth: true
                text: action.label
                color: action.onTone
                font.pixelSize: Appearance.font.pixelSize.normal
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                text: "chevron_right"
                iconSize: 18
                color: action.onTone
                opacity: 0.55
            }
        }
    }

    component StatusPill: Rectangle {
        id: pill
        property string label
        property bool active: false
        implicitWidth: pillText.implicitWidth + 20
        implicitHeight: 26
        radius: height / 2
        color: pill.active
            ? Appearance.colors.colPrimaryContainer
            : Appearance.colors.colSurfaceContainerHighest

        StyledText {
            id: pillText
            anchors.centerIn: parent
            text: pill.label
            color: pill.active
                ? Appearance.colors.colOnPrimaryContainer
                : Appearance.colors.colOnSurfaceVariant
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Medium
        }
    }
}
