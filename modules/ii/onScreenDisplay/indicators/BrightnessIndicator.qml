import qs
import qs.services
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.modules.ii.onScreenDisplay

OsdValueIndicator {
    id: root
    property var focusedScreen: GlobalStates.osdScreen
    property var brightnessMonitor: Brightness.getMonitorForScreen(focusedScreen)

    icon: Hyprsunset.temperatureActive ? "routine" : "light_mode"
    rotateIcon: true
    scaleIcon: true
    name: Translation.tr("Brightness")
        + (Brightness.backendLabelFor(focusedScreen) !== ""
            ? " · " + Brightness.backendLabelFor(focusedScreen) : "")
    value: root.brightnessMonitor?.brightness ?? 0.5
}