pragma ComponentBehavior: Bound

import qs.modules.common
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * HSV colour picker: hue strip, saturation/value square, hex field and a
 * palette made of the current theme's colours plus recently used ones.
 */
Popup {
    id: root

    property color selectedColor: ScreenshotEditor.color
    property real hue: 0
    property real saturation: 1
    property real value: 1

    signal colorSelected(color color)

    width: 280
    padding: 12
    modal: false
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

    background: Rectangle {
        color: Appearance.colors.colUiPopupBackground
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        radius: Appearance.rounding.normal
    }

    function syncFromColor(color) {
        const hsv = ScreenshotEditor.colorToHsv(color);
        root.hue = hsv.h;
        root.saturation = hsv.s;
        root.value = hsv.v;
    }

    function applyHsv() {
        root.selectedColor = ScreenshotEditor.hsvToColor(root.hue, root.saturation, root.value);
        root.colorSelected(root.selectedColor);
    }

    onOpened: root.syncFromColor(ScreenshotEditor.color)
    onClosed: ScreenshotEditor.pushRecentColor(root.selectedColor)

    ColumnLayout {
        anchors.fill: parent
        spacing: 8

        // Hue strip.
        Canvas {
            id: hueStrip
            Layout.fillWidth: true
            Layout.preferredHeight: 18
            onPaint: {
                const ctx = getContext("2d");
                const gradient = ctx.createLinearGradient(0, 0, width, 0);
                for (let i = 0; i <= 6; ++i) gradient.addColorStop(i / 6, Qt.hsva(i / 6, 1, 1, 1));
                ctx.fillStyle = gradient;
                ctx.fillRect(0, 0, width, height);
            }
            MouseArea {
                anchors.fill: parent
                onPositionChanged: (mouse) => {
                    if (!pressed) return;
                    root.hue = Math.max(0, Math.min(360, mouse.x / parent.width * 360));
                    root.applyHsv();
                }
            }
        }

        // Saturation / value square.
        Canvas {
            id: svSquare
            Layout.fillWidth: true
            Layout.preferredHeight: 160
            onPaint: {
                const ctx = getContext("2d");
                ctx.fillStyle = Qt.hsva(root.hue / 360, 1, 1, 1);
                ctx.fillRect(0, 0, width, height);
                const white = ctx.createLinearGradient(0, 0, width, 0);
                white.addColorStop(0, "#ffffff");
                white.addColorStop(1, "rgba(255,255,255,0)");
                ctx.fillStyle = white;
                ctx.fillRect(0, 0, width, height);
                const black = ctx.createLinearGradient(0, 0, 0, height);
                black.addColorStop(0, "rgba(0,0,0,0)");
                black.addColorStop(1, "#000000");
                ctx.fillStyle = black;
                ctx.fillRect(0, 0, width, height);
            }
            Connections {
                target: root
                function onHueChanged() { svSquare.requestPaint(); }
            }
            MouseArea {
                anchors.fill: parent
                onPositionChanged: (mouse) => {
                    if (!pressed) return;
                    root.saturation = Math.max(0, Math.min(1, mouse.x / parent.width));
                    root.value = Math.max(0, Math.min(1, 1 - mouse.y / parent.height));
                    root.applyHsv();
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: hexField
                Layout.fillWidth: true
                text: root.selectedColor.toString()
                font.family: Appearance.font.family.monospace
                color: Appearance.colors.colOnLayer1
                background: Rectangle {
                    color: Appearance.colors.colLayer1
                    radius: Appearance.rounding.small
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant
                }
                onAccepted: {
                    root.selectedColor = text;
                    root.syncFromColor(root.selectedColor);
                    root.colorSelected(root.selectedColor);
                }
                Connections {
                    target: root
                    function onSelectedColorChanged() { hexField.text = root.selectedColor.toString(); }
                }
            }

            Rectangle {
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                radius: Appearance.rounding.small
                color: root.selectedColor
                border.width: 1
                border.color: Appearance.colors.colOutline
            }
        }

        // Theme palette + recent colours.
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [
                    Appearance.colors.colPrimary,
                    Appearance.colors.colSecondary,
                    Appearance.colors.colTertiary,
                    Appearance.colors.colError,
                    "#ffffff",
                    "#000000"
                ].concat(ScreenshotEditor.recentColors)
                delegate: Rectangle {
                    required property var modelData
                    width: 22
                    height: 22
                    radius: Appearance.rounding.full
                    color: modelData
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            root.selectedColor = parent.modelData;
                            root.syncFromColor(root.selectedColor);
                            root.colorSelected(root.selectedColor);
                        }
                    }
                }
            }
        }
    }
}
