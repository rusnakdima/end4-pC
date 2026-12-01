import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth

import qs.modules.ii.sidebarRight.quickToggles.classicStyle

AbstractQuickPanel {
    id: root
    Layout.alignment: Qt.AlignHCenter
    implicitWidth: buttonGroup.implicitWidth
    implicitHeight: buttonGroup.implicitHeight
    color: "transparent"

    ButtonGroup {
        id: buttonGroup
        spacing: 5
        padding: 5
        // The section above paints the card (the sliders and notification
        // cards do the same), so the panel must not paint a second one.
        color: "transparent"

        // The same list the Settings → Control Center pane edits. Keeping the
        // panel a Repeater means the switches there have a visible effect.
        function sourceForToggle(id) {
            switch (id) {
                case "network": return Qt.resolvedUrl("classicStyle/NetworkToggle.qml");
                case "bluetooth": return Qt.resolvedUrl("classicStyle/BluetoothToggle.qml");
                case "hotspot": return Qt.resolvedUrl("classicStyle/HotspotToggle.qml");
                case "nightLight": return Qt.resolvedUrl("classicStyle/NightLight.qml");
                case "liveWallpaper": return Qt.resolvedUrl("classicStyle/LiveWallpaperToggle.qml");
                case "gameMode": return Qt.resolvedUrl("classicStyle/GameMode.qml");
                case "idleInhibitor": return Qt.resolvedUrl("classicStyle/IdleInhibitor.qml");
                case "easyEffects": return Qt.resolvedUrl("classicStyle/EasyEffectsToggle.qml");
                case "cloudflareWarp": return Qt.resolvedUrl("classicStyle/CloudflareWarp.qml");
                default: return "";
            }
        }

        Repeater {
            model: Config.options.sidebar.quickToggles.classic.toggles
            delegate: Loader {
                required property string modelData
                source: buttonGroup.sourceForToggle(modelData)
                onLoaded: {
                    if (!item || ["network", "bluetooth", "hotspot"].indexOf(modelData) === -1) return;
                    const id = modelData;
                    item.altAction = () => {
                        if (id === "network") root.openWifiDialog();
                        else if (id === "bluetooth") root.openBluetoothDialog();
                        else root.openHotspotDialog();
                    };
                }
            }
        }
    }
}
