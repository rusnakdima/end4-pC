pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.services

/** Short ripple at the pointer on each non-consuming left/right mouse bind. */
Scope {
    id: root

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: overlayLoader
            required property var modelData
            active: MouseClickHighlight.enabled

            sourceComponent: PanelWindow {
                id: window

                screen: overlayLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:mouseClickRipple"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                mask: Region { item: null }

                Item {
                    id: ripple

                    // Cursor position is global; each screen converts it to
                    // local coordinates and only paints when it contains it.
                    property real localX: MouseClickHighlight.position.x - (window.screen?.x ?? 0)
                    property real localY: MouseClickHighlight.position.y - (window.screen?.y ?? 0)
                    readonly property bool onThisScreen: localX >= 0 && localY >= 0
                        && localX <= window.width && localY <= window.height
                    readonly property color rippleColor: {
                        const overlay = Config.options.overlay;
                        switch (MouseClickHighlight.button) {
                        case "right": return overlay.mouseClickRippleSecondaryColor;
                        case "finger3": return overlay.mouseClickRippleFinger3Color;
                        case "finger4": return overlay.mouseClickRippleFinger4Color;
                        case "finger5": return overlay.mouseClickRippleFinger5Color;
                        default: return overlay.mouseClickRipplePrimaryColor;
                        }
                    }

                    x: localX - 60
                    y: localY - 60
                    width: 120
                    height: 120
                    visible: onThisScreen

                    Rectangle {
                        id: ring
                        anchors.centerIn: parent
                        width: 120
                        height: 120
                        radius: 60
                        color: "transparent"
                        border.width: 3
                        border.color: ripple.rippleColor
                        scale: 0.2
                        opacity: 0
                    }

                    NumberAnimation {
                        id: growAnimation
                        target: ring
                        property: "scale"
                        from: 0.2
                        to: 1
                        duration: 480
                    }

                    NumberAnimation {
                        id: fadeAnimation
                        target: ring
                        property: "opacity"
                        from: 0.9
                        to: 0
                        duration: 480
                    }

                    Connections {
                        target: MouseClickHighlight
                        enabled: ripple.onThisScreen
                        function onSequenceChanged() {
                            growAnimation.restart();
                            fadeAnimation.restart();
                        }
                    }
                }
            }
        }
    }
}
