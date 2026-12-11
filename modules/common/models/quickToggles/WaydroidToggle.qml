import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

QuickToggleModel {
    name: Translation.tr("Waydroid")
    statusText: Waydroid.statusText
    hasStatusText: true
    tooltipText: Translation.tr("Waydroid session | Left-click start+show/stop, right-click full UI")
    icon: "android"

    toggled: Waydroid.session === "RUNNING" || Waydroid.container === "RUNNING"
    available: !Waydroid.busy
    mainAction: () => Waydroid.toggle()
    hasMenu: true
}
