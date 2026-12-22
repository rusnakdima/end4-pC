import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.sidebarRight.wifiNetworks

ContentPage {
    id: page
    forceWidth: true

    // Exposed for the hosted Qt Test harness, which cannot call findChild on
    // a QML object. The named items below are the real page items.
    readonly property var connectionSectionItem: connectionSection
    readonly property var availableSectionItem: availableSection
    readonly property var savedSectionItem: savedSection
    readonly property var enabledSwitchItem: enabledSwitch
    readonly property var emptyStateItem: emptyState
    readonly property var availableSearchItem: availableSearch
    readonly property var savedSearchItem: savedSearch

    // Filterable lists: the service values by default, writable so the hosted
    // tests can drive the search with fixtures. The search field itself owns
    // the query text; the page only reads it.
    property var availableNetworks: Network.friendlyWifiNetworks
    property var savedNetworks: Network.savedWifiSsids
    readonly property string availableFilter: availableSearch.text
    readonly property string savedFilter: savedSearch.text
    // A search row only earns its space once a list is actually long.
    readonly property int searchThreshold: 4

    readonly property var filteredAvailableNetworks: filterNetworks(availableNetworks, availableFilter)
    readonly property var filteredSavedNetworks: filterNetworks(savedNetworks, savedFilter)

    // Pure: case-insensitive substring match over an SSID (or a bare string).
    // An empty query keeps the list untouched.
    function filterNetworks(list, query) {
        const q = String(query ?? "").trim().toLowerCase();
        if (q === "") return list ?? [];
        return (list ?? []).filter(item => {
            const label = typeof item === "string" ? item : String(item?.ssid ?? item?.name ?? "");
            return label.toLowerCase().includes(q);
        });
    }

    // Thin wrappers keep the page testable without touching NetworkManager and
    // give every row the same write path the right-pane dialog uses.
    function connectNetwork(ap) {
        if (ap === null || ap === undefined) return;
        Network.connectToWifiNetwork(ap);
    }

    function disconnectNetwork(ssid) {
        if (String(ssid ?? "") === "") return;
        Network.disconnectWifiNetwork(ssid);
    }

    function forgetNetwork(ssid) {
        if (String(ssid ?? "") === "") return;
        Network.forgetWifiNetwork(ssid);
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 20

        ContentSection {
            id: connectionSection
            objectName: "wifiConnectionSection"
            icon: "wifi"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Connection")

            GroupedList {
                ConfigSwitch {
                    id: enabledSwitch
                    objectName: "wifiEnabledSwitch"
                    buttonIcon: "wifi"
                    text: Translation.tr("Wi-Fi")
                    checked: Network.wifiEnabled
                    onCheckedChanged: Network.enableWifi(checked)
                }
                ConfigSwitch {
                    buttonIcon: "sync"
                    text: Translation.tr("Scanning")
                    checked: Network.wifiScanning
                    enabled: Network.wifiEnabled
                    // ConfigSwitch is checkable: a click breaks the imperative
                    // `checked` binding. Restore it before starting a scan so
                    // the switch follows the service and can be clicked again.
                    onUserToggled: value => {
                        checked = Qt.binding(() => Network.wifiScanning)
                        if (value && !Network.wifiScanning) Network.rescanWifi()
                    }
                }
            }
        }

        ContentSection {
            id: availableSection
            objectName: "wifiAvailableSection"
            icon: "wifi_find"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Available networks")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                InlineFilterField {
                    id: availableSearch
                    objectName: "wifiAvailableSearch"
                    Layout.fillWidth: true
                    visible: page.availableNetworks.length > page.searchThreshold
                    placeholderText: Translation.tr("Search networks")
                }

                StyledText {
                    id: emptyState
                    objectName: "wifiEmptyState"
                    Layout.fillWidth: true
                    // An empty card must still read as an intentional empty
                    // state, not as a clipped or forgotten row.
                    Layout.minimumHeight: 72
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.WordWrap
                    visible: page.filteredAvailableNetworks.length === 0
                    text: page.availableFilter.trim() !== "" && page.availableNetworks.length > 0
                        ? Translation.tr("No matching networks")
                        : Network.wifiEnabled
                            ? Translation.tr("No networks found. Try scanning again.")
                            : Translation.tr("Wi-Fi is off. Turn it on to see networks.")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                Repeater {
                    model: page.filteredAvailableNetworks
                    // WifiNetworkItem declares wifiNetwork as required, so the
                    // delegate must supply it at creation. A Loader cannot and
                    // silently fails with status Error, leaving an empty row.
                    delegate: WifiNetworkItem {
                        required property WifiAccessPoint modelData
                        wifiNetwork: modelData
                        showSettingsButton: true
                        Layout.fillWidth: true
                    }
                }
            }
        }

        ContentSection {
            id: savedSection
            objectName: "wifiSavedSection"
            icon: "bookmark"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("Saved networks")

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                InlineFilterField {
                    id: savedSearch
                    objectName: "wifiSavedSearch"
                    Layout.fillWidth: true
                    visible: page.savedNetworks.length > page.searchThreshold
                    placeholderText: Translation.tr("Search saved networks")
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: page.filteredSavedNetworks.length === 0
                    text: page.savedFilter.trim() !== "" && page.savedNetworks.length > 0
                        ? Translation.tr("No matching networks")
                        : Translation.tr("No saved networks")
                    color: Appearance.colors.colOnSurfaceVariant
                    font.pixelSize: Appearance.font.pixelSize.small
                }

                Repeater {
                    model: page.filteredSavedNetworks
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: modelData
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: Appearance.font.pixelSize.normal
                            elide: Text.ElideRight
                        }
                        RippleButton {
                            Layout.preferredHeight: 32
                            Layout.preferredWidth: 32
                            buttonRadius: Appearance.rounding.small
                            colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
                            enabled: modelData !== Network.active?.ssid
                            onClicked: page.connectNetwork(Network.wifiNetworks.find(ap => ap.ssid === modelData))
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 18
                                text: "link"
                                color: Appearance.colors.colPrimary
                            }
                        }
                        RippleButton {
                            Layout.preferredHeight: 32
                            Layout.preferredWidth: 32
                            buttonRadius: Appearance.rounding.small
                            colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
                            onClicked: page.disconnectNetwork(modelData)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 18
                                text: "link_off"
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                        RippleButton {
                            Layout.preferredHeight: 32
                            Layout.preferredWidth: 32
                            buttonRadius: Appearance.rounding.small
                            colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 0.7)
                            onClicked: page.forgetNetwork(modelData)
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                iconSize: 18
                                text: "delete"
                                color: Appearance.colors.colError
                            }
                        }
                    }
                }
            }
        }
    }
}
