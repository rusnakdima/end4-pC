import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.waffle.looks
import qs.modules.waffle.bar

/**
 * Waffle-family counterpart of the ii utility button. Uses the same
 * bar.utilButtons.showSessionRestore toggle so the setting is shared.
 */
BarIconButton {
    id: root

    iconName: "arrow-sync"
    iconSize: 20
    iconMonochrome: true
    padding: 4
    tooltipText: Translation.tr("Session restore")

    onClicked: menu.active = true

    BarMenu {
        id: menu
        model: [
            {
                iconName: "arrow-sync",
                text: Translation.tr("Save current session"),
                action: () => SessionRestore.save("")
            }
        ].concat(SessionRestore.sessions.map(session => ({
            iconName: "arrow-clockwise",
            text: session.name,
            action: () => SessionRestore.restore(session.name)
        })))
    }
}
