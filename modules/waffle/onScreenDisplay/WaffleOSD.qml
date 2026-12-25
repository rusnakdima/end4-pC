import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.waffle.looks

Scope {
    id: root

    property string currentIndicator: "volume"
    property var indicators: [
        {
            id: "volume",
            sourceUrl: "VolumeOSD.qml",
            globalStateValue: "osdVolumeOpen"
        },
        {
            id: "brightness",
            sourceUrl: "BrightnessOSD.qml",
            globalStateValue: "osdBrightnessOpen"
        },
    ]

    function triggerBrightnessOsd() {
        // Purely visual: never close panels or touch focus.
        root.currentIndicator = "brightness";
        GlobalStates.osdBrightnessOpen = true;
    }

    function triggerVolumeOSD() {
        root.currentIndicator = "volume";
        GlobalStates.osdVolumeOpen = true;
    }

    // Listen to brightness changes
    Connections {
        target: Brightness
        function onBrightnessChanged(screenName) {
            GlobalStates.osdScreenName = screenName ?? "";
            GlobalStates.osdVolumeOverride = -1;
            GlobalStates.osdVolumeDeviceName = "";
            root.triggerBrightnessOsd();
        }
    }

    // Listen to the pactl-backed volume state the sliders use
    Connections {
        target: Audio
        function onValueChanged() {
            if (!Audio.ready) return;
            GlobalStates.osdScreenName = "";
            GlobalStates.osdVolumeOverride = -1;
            GlobalStates.osdVolumeDeviceName = "";
            root.triggerVolumeOSD();
        }
        function onOutputMutedChanged() {
            if (!Audio.ready) return;
            GlobalStates.osdScreenName = "";
            GlobalStates.osdVolumeOverride = -1;
            GlobalStates.osdVolumeDeviceName = "";
            root.triggerVolumeOSD();
        }
    }

    Connections {
        target: Audio
        function onWheelVolumeChanged(screenName, deviceName, value, muted) {
            GlobalStates.osdScreenName = screenName ?? "";
            GlobalStates.osdVolumeOverride = value;
            GlobalStates.osdVolumeMutedOverride = muted;
            GlobalStates.osdVolumeDeviceName = AudioDevices.sink(deviceName)?.description || deviceName;
            root.triggerVolumeOSD();
        }
    }

    // Open when global state changes
    Connections {
        target: GlobalStates

        function onOsdBrightnessOpenChanged() {
            if (GlobalStates.osdBrightnessOpen)
                panelLoader.active = true;
        }
        function onOsdVolumeOpenChanged() {
            if (GlobalStates.osdVolumeOpen)
                panelLoader.active = true;
        }
    }

    // The actual thing
    Loader {
        id: panelLoader
        active: false
        onActiveChanged: {
            if (active) return;
            root.indicators.forEach(i => {
                GlobalStates[i.globalStateValue] = false;
            });
        }
        sourceComponent: PanelWindow {
            id: panelWindow
            // Bind at creation so the freshly spawned OSD is already on the
            // focused monitor (the old change-only handler fired too late).
            screen: GlobalStates.osdScreen
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            color: "transparent"
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:wOnScreenDisplay"
            WlrLayershell.layer: WlrLayer.Overlay
            anchors {
                top: !Config.options.waffles.bar.bottom
                bottom: Config.options.waffles.bar.bottom
            }
            mask: Region {
                item: osdIndicatorLoader
            }

            implicitWidth: osdIndicatorLoader.implicitWidth
            implicitHeight: osdIndicatorLoader.implicitHeight

            Loader {
                id: osdIndicatorLoader
                anchors.fill: parent
                source: root.indicators.find(i => i.id === root.currentIndicator)?.sourceUrl

                Connections {
                    target: osdIndicatorLoader.item
                    function onClosed() {
                        panelLoader.active = false;
                        GlobalStates[root.indicators.find(i => i.id === root.currentIndicator)?.globalStateValue] = false;
                    }
                }

                Behavior on source {
                    id: switchBehavior

                    SequentialAnimation {
                        id: switchAnim
                        // Animate close of current indicator
                        ScriptAction {
                            script: {
                                osdIndicatorLoader.item.close();
                            }
                        }
                        // Wait for close anim
                        PauseAnimation {
                            duration: osdIndicatorLoader.item.closeAnimDuration
                        }
                        PropertyAction {} // The source change happens here
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "osd"

        function trigger() {
            root.trigger();
        }
    }

    CompositorGlobalShortcut {
        name: "osdTrigger"
        description: "Triggers OSD display"

        onPressed: root.trigger()
    }
}
