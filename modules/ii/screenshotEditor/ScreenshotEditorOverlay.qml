pragma ComponentBehavior: Bound

import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

/**
 * Full-screen overlay that hosts the native screenshot annotation editor.
 * Mirrors the region selector's layer-shell setup: one overlay on the snip's
 * monitor, keyboard focus on demand.
 */
PanelWindow {
    id: root

    visible: ScreenshotEditor.open
    color: "transparent"
    WlrLayershell.namespace: "quickshell:screenshotEditor"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusionMode: ExclusionMode.Ignore
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }
    screen: ScreenshotEditor.sourceScreen ?? WM.focusedScreen

    property bool confirmDiscard: false

    readonly property real viewScale: ScreenshotEditor.fitScale(
        canvas.implicitWidth, canvas.implicitHeight, width - 160, height - 200)

    Rectangle {
        anchors.fill: parent
        color: ColorUtils.transparentize("#000000", 0.4)
        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (ScreenshotEditor.dirty) root.confirmDiscard = true;
                else ScreenshotEditor.close();
            }
        }
    }

    Rectangle {
        id: card
        anchors.centerIn: parent
        width: Math.min(root.width - 80, canvas.implicitWidth * root.viewScale + 40)
        height: Math.min(root.height - 120, canvas.implicitHeight * root.viewScale + toolbar.implicitHeight + 60)
        radius: Appearance.rounding.large
        color: Appearance.colors.colLayer0
        border.width: 1
        border.color: Appearance.colors.colOutlineVariant
        StyledRectangularShadow { target: card }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 10
            spacing: 8

            AnnotationToolbar {
                id: toolbar
                Layout.fillWidth: true
                onColorRequested: colorPicker.open()
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                Item {
                    anchors.centerIn: parent
                    width: Math.ceil(canvas.width * root.viewScale)
                    height: Math.ceil(canvas.height * root.viewScale)

                    AnnotationCanvas {
                        id: canvas
                        width: implicitWidth
                        height: implicitHeight
                        scale: root.viewScale
                        transformOrigin: Item.TopLeft
                        sourcePath: ScreenshotEditor.sourcePath
                        region: ScreenshotEditor.region
                        strokes: ScreenshotEditor.strokes
                        tool: ScreenshotEditor.tool
                        color: ScreenshotEditor.color
                        brushSize: ScreenshotEditor.brushSize
                        viewScale: root.viewScale
                        onStrokeFinished: (stroke) => ScreenshotEditor.addStroke(stroke)
                    }
                }
            }
        }
    }

    ColorPickerPopup {
        id: colorPicker
        selectedColor: ScreenshotEditor.color
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        onColorSelected: (color) => { ScreenshotEditor.color = color; }
    }

    // Discard confirmation, shown when closing or replacing a dirty canvas.
    Rectangle {
        visible: root.confirmDiscard
        anchors.fill: parent
        color: ColorUtils.transparentize("#000000", 0.6)

        MouseArea { anchors.fill: parent }

        Rectangle {
            anchors.centerIn: parent
            width: 360
            height: 150
            radius: Appearance.rounding.normal
            color: Appearance.colors.colLayer1
            border.width: 1
            border.color: Appearance.colors.colOutlineVariant

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 12

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Discard the annotation?")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer1
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    spacing: 8

                    ToolbarButton {
                        implicitWidth: 90
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Cancel")
                            color: Appearance.colors.colOnLayer1
                        }
                        onClicked: root.confirmDiscard = false
                    }
                    ToolbarButton {
                        implicitWidth: 90
                        colBackground: Appearance.colors.colError
                        colBackgroundHover: Appearance.colors.colErrorHover
                        contentItem: StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Translation.tr("Discard")
                            color: Appearance.colors.colOnError
                        }
                        onClicked: {
                            root.confirmDiscard = false;
                            ScreenshotEditor.close();
                        }
                    }
                }
            }
        }
    }

    FocusScope {
        anchors.fill: parent
        focus: root.visible

        Keys.onPressed: (event) => {
            const ctrl = (event.modifiers & Qt.ControlModifier) !== 0;
            if (event.key === Qt.Key_Escape) {
                if (root.confirmDiscard) root.confirmDiscard = false;
                else if (ScreenshotEditor.dirty) root.confirmDiscard = true;
                else ScreenshotEditor.close();
            } else if (ctrl && event.key === Qt.Key_Z) {
                event.shiftModifier ? ScreenshotEditor.redo() : ScreenshotEditor.undo();
            } else if (ctrl && event.key === Qt.Key_Y) {
                ScreenshotEditor.redo();
            } else if (ctrl && event.key === Qt.Key_C) {
                ScreenshotEditor.copyToClipboard();
            } else if (ctrl && event.key === Qt.Key_S) {
                ScreenshotEditor.saveToDefaultLocation();
            } else if (event.key === Qt.Key_BracketLeft) {
                ScreenshotEditor.brushSize = Math.max(1, ScreenshotEditor.brushSize - 1);
            } else if (event.key === Qt.Key_BracketRight) {
                ScreenshotEditor.brushSize = Math.min(32, ScreenshotEditor.brushSize + 1);
            } else if (!ctrl) {
                const tools = { P: "pen", H: "highlighter", E: "eraser", L: "line", A: "arrow", R: "rect", O: "ellipse" };
                const chosen = tools[String.fromCharCode(event.key).toUpperCase()];
                if (chosen) ScreenshotEditor.tool = chosen;
            }
            event.accepted = true;
        }
    }
}
