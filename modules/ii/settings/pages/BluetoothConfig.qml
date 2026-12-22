import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

ContentPage {
    id: page
    forceWidth: true

    // The hosted Qt Test harness cannot call findChild on a QML object, so
    // the real items are exposed as named properties for assertions.
    readonly property var bluetoothSectionItem: bluetoothSection
    readonly property var pairedSectionItem: pairedSection
    readonly property var nearbySectionItem: nearbySection
    readonly property var enabledSwitchItem: enabledSwitch
    readonly property var emptyStateItem: emptyState
    readonly property var errorLabelItem: errorLabel
    readonly property var pairedSearchItem: pairedSearch
    readonly property var nearbySearchItem: nearbySearch

    // Search state lives in the fields; the page only reads it. A search row
    // only earns its space once a list is actually long.
    readonly property string pairedFilter: pairedSearch.text
    readonly property string nearbyFilter: nearbySearch.text
    readonly property int searchThreshold: 4

    readonly property var allPairedDevices: [...page.connectedDevices, ...page.pairedDevices]
    readonly property var filteredPairedDevices: filterDevices(allPairedDevices, pairedFilter)
    readonly property var filteredNearbyDevices: filterDevices(nearbyDevices, nearbyFilter)

    // Pure: case-insensitive substring match over a device name or address.
    // An empty query keeps the list untouched.
    function filterDevices(list, query) {
        const q = String(query ?? "").trim().toLowerCase();
        if (q === "") return list ?? [];
        return (list ?? []).filter(device => {
            const label = `${device?.name ?? ""} ${device?.address ?? ""}`.toLowerCase();
            return label.includes(q);
        });
    }

    // Writable so the hosted tests can exercise the empty/error states without
    // talking to a real adapter. Defaults follow the service in production.
    property var connectedDevices: BluetoothStatus.connectedDevices
    property var pairedDevices: BluetoothStatus.pairedButNotConnectedDevices
    property var nearbyDevices: BluetoothStatus.unpairedDevices
    property string actionError: ""

    Connections {
        target: BluetoothStatus
        function onLastActionErrorChanged() {
            page.actionError = BluetoothStatus.lastActionError;
        }
    }

    // Thin wrappers keep the page testable and give every row the same write
    // path the right-pane dialog uses.
    function connectDevice(device) {
        if (device === null || device === undefined) return;
        page.actionError = "";
        BluetoothStatus.runAction("connect", device.address);
    }

    function disconnectDevice(device) {
        if (device === null || device === undefined) return;
        page.actionError = "";
        BluetoothStatus.runAction("disconnect", device.address);
    }

    function pairDevice(device) {
        if (device === null || device === undefined) return;
        page.actionError = "";
        BluetoothStatus.runAction("pair", device.address);
    }

    function forgetDevice(device) {
        if (device === null || device === undefined) return;
        page.actionError = "";
        BluetoothStatus.runAction("forget", device.address);
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20

        ContentSection {
            id: bluetoothSection
            objectName: "bluetoothSection"
            icon: "bluetooth"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Bluetooth")

            GroupedList {
                ConfigSwitch {
                    id: enabledSwitch
                    objectName: "bluetoothEnabledSwitch"
                    buttonIcon: "bluetooth"
                    text: Translation.tr("Bluetooth")
                    checked: BluetoothStatus.enabled
                    onCheckedChanged: BluetoothStatus.setPower(checked)
                }
                ConfigSwitch {
                    buttonIcon: "sync"
                    text: Translation.tr("Discover devices")
                    checked: BluetoothStatus.discovering
                    enabled: BluetoothStatus.enabled
                    onCheckedChanged: {
                        if (checked && !BluetoothStatus.discovering) BluetoothStatus.startDiscovery();
                        else if (!checked && BluetoothStatus.discovering) BluetoothStatus.stopDiscovery();
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: !BluetoothStatus.available
                text: Translation.tr("Bluetooth is unavailable on this device.")
                color: Appearance.colors.colOnSurfaceVariant
                font.pixelSize: Appearance.font.pixelSize.small
            }
        }

        ContentSection {
            id: pairedSection
            objectName: "bluetoothPairedSection"
            icon: "link"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Paired devices")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                StyledText {
                    id: errorLabel
                    objectName: "bluetoothActionError"
                    Layout.fillWidth: true
                    visible: page.actionError !== ""
                    text: page.actionError
                    color: Appearance.colors.colError
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                InlineFilterField {
                    id: pairedSearch
                    objectName: "bluetoothPairedSearch"
                    Layout.fillWidth: true
                    visible: page.allPairedDevices.length > page.searchThreshold
                    placeholderText: Translation.tr("Search devices")
                }

                StyledText {
                    id: emptyState
                    objectName: "bluetoothEmptyState"
                    Layout.fillWidth: true
                    visible: page.filteredPairedDevices.length === 0
                    text: page.pairedFilter.trim() !== "" && page.allPairedDevices.length > 0
                        ? Translation.tr("No matching devices")
                        : BluetoothStatus.enabled
                            ? Translation.tr("No paired devices. Discover devices to pair one.")
                            : Translation.tr("Bluetooth is off. Turn it on to see devices.")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                Repeater {
                    model: page.filteredPairedDevices
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        MaterialSymbol {
                            iconSize: 20
                            text: Icons.getBluetoothDeviceMaterialSymbol(modelData.icon ?? "")
                            color: Appearance.colors.colOnSurface
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            StyledText {
                                Layout.fillWidth: true
                                text: (modelData.name ?? "") !== "" ? modelData.name : (modelData.address ?? "")
                                color: Appearance.colors.colOnSurface
                                font.pixelSize: Appearance.font.pixelSize.normal
                                elide: Text.ElideRight
                            }
                            StyledText {
                                visible: !!modelData.batteryAvailable
                                text: Math.round(Number(modelData.battery ?? 0) * 100) + "%"
                                color: Appearance.colors.colOnSurfaceVariant
                                font.pixelSize: Appearance.font.pixelSize.small
                            }
                        }
                        RippleButton {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colTertiaryContainer
                            colRipple: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.8)
                            buttonIcon: "settings"
                            onClicked: GlobalStates.openSettingsDetail(
                                "bluetooth",
                                modelData.address ?? "",
                                (modelData.name ?? "") !== "" ? modelData.name : (modelData.address ?? ""),
                                "bluetooth")
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 16
                                text: "settings"
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                        RippleButton {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colTertiaryContainer
                            colRipple: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.8)
                            enabled: BluetoothStatus.enabled
                            onClicked: modelData.connected
                                ? page.disconnectDevice(modelData)
                                : page.connectDevice(modelData)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 18
                                text: modelData.connected ? "link_off" : "link"
                                color: Appearance.colors.colPrimary
                            }
                        }
                        RippleButton {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colTertiaryContainer
                            colRipple: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.8)
                            enabled: BluetoothStatus.enabled
                            onClicked: page.forgetDevice(modelData)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 18
                                text: "delete"
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }
        }

        ContentSection {
            id: nearbySection
            objectName: "bluetoothNearbySection"
            icon: "bluetooth_searching"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Nearby devices")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                InlineFilterField {
                    id: nearbySearch
                    objectName: "bluetoothNearbySearch"
                    Layout.fillWidth: true
                    visible: page.nearbyDevices.length > page.searchThreshold
                    placeholderText: Translation.tr("Search devices")
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: page.filteredNearbyDevices.length === 0
                    text: page.nearbyFilter.trim() !== "" && page.nearbyDevices.length > 0
                        ? Translation.tr("No matching devices")
                        : Translation.tr("No nearby devices found")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                Repeater {
                    model: page.filteredNearbyDevices
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        MaterialSymbol {
                            iconSize: 20
                            text: Icons.getBluetoothDeviceMaterialSymbol(modelData.icon ?? "")
                            color: Appearance.colors.colOnSurface
                        }
                        StyledText {
                            Layout.fillWidth: true
                            text: (modelData.name ?? "") !== "" ? modelData.name : (modelData.address ?? "")
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.normal
                            elide: Text.ElideRight
                        }
                        RippleButton {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colTertiaryContainer
                            colRipple: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.8)
                            buttonIcon: "settings"
                            onClicked: GlobalStates.openSettingsDetail(
                                "bluetooth",
                                modelData.address ?? "",
                                (modelData.name ?? "") !== "" ? modelData.name : (modelData.address ?? ""),
                                "bluetooth")
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 16
                                text: "settings"
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                        RippleButton {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colTertiaryContainer
                            colRipple: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.8)
                            enabled: BluetoothStatus.enabled
                            onClicked: page.pairDevice(modelData)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 18
                                text: "add"
                                color: Appearance.colors.colPrimary
                            }
                        }
                    }
                }
            }
        }
    }
}
