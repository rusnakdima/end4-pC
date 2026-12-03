pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Bar entry for hypr-persist session restore. Follows the same Material /
 * legacy button split as the other util buttons in this row.
 */
Item {
    id: root
    property color contentColor: Appearance.colors.colOnLayer2
    property bool vertical: Config.options.bar.vertical
    readonly property bool isMaterial: Config.options.bar.cornerStyle === 3 || Config.options.bar.cornerStyle === 4

    // The wrapper follows whichever button is active. UtilButton grows from
    // 26 to 54 on hover; keeping the wrapper fixed would make this button the
    // only one in the util row that does not expand.
    readonly property Item activeButton: materialLoader.active ? materialLoader.item : legacyLoader.item
    implicitWidth: root.activeButton?.implicitWidth
        ?? (root.vertical ? Appearance.sizes.verticalBarWidth - 14 : 26)
    implicitHeight: root.activeButton?.implicitHeight ?? 26

    function toggleMenu() { menuLoader.active = !menuLoader.active }
    function closeMenu() { menuLoader.active = false }

    Component {
        id: materialButton
        UtilButton {
            iconText: "settings_backup_restore"
            // Keep the open-menu state visible after the pointer leaves.
            forceHovered: menuLoader.active
            onClicked: (event) => root.toggleMenu()
        }
    }

    Component {
        id: legacyButton
        CircleUtilButton {
            onClicked: (event) => root.toggleMenu()
            MaterialSymbol {
                anchors.centerIn: parent
                fill: 1
                text: "settings_backup_restore"
                iconSize: Appearance.font.pixelSize.large
                color: root.contentColor
            }
        }
    }

    Loader {
        id: materialLoader
        active: root.isMaterial
        visible: active
        sourceComponent: materialButton
        anchors.centerIn: parent
    }

    Loader {
        id: legacyLoader
        active: !root.isMaterial
        visible: active
        sourceComponent: legacyButton
        anchors.centerIn: parent
    }

    // A PopupWindow must be the root of its own file, hence the separate menu.
    Loader {
        id: menuLoader
        active: false
        sourceComponent: SessionRestoreMenu {
            anchor {
                window: root.QsWindow.window
                item: root
                gravity: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
                edges: Config.options.bar.vertical
                    ? (Config.options.bar.bottom ? Edges.Left : Edges.Right)
                    : (Config.options.bar.bottom ? Edges.Top : Edges.Bottom)
            }
            onMenuClosed: root.closeMenu()
        }
    }
}
