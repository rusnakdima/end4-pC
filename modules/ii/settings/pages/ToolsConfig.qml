import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    // Utility buttons were relocated out of ControlCenterConfig; keep the
    // visibility helper local instead of reading BarConfig's `page` scope.
    readonly property var barOptions: Config.options.bar
    readonly property var usedWidgets: {
        const layouts = barOptions.layouts ?? {};
        return [...(layouts.leftLayout ?? []), ...(layouts.middleLayout ?? []), ...(layouts.rightLayout ?? [])];
    }
    function isUsed(id) { return page.usedWidgets.includes(id) }

    ColumnLayout {
        id: mainLayout
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "select_window"
            shape: MaterialShape.Shape.SoftBurst
            title: Translation.tr("Overlay")

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "high_density"
                    text: Translation.tr("Enable opening zoom animation")
                    checked: Config.options.overlay.openingZoomAnimation
                    onCheckedChanged: {
                        Config.options.overlay.openingZoomAnimation = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "texture"
                    text: Translation.tr("Darken screen")
                    checked: Config.options.overlay.darkenScreen
                    onCheckedChanged: {
                        Config.options.overlay.darkenScreen = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "mouse"
                    text: Translation.tr("Mouse click ripple")
                    checked: Config.options.overlay.mouseClickRipple
                    onCheckedChanged: {
                        Config.options.overlay.mouseClickRipple = checked;
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Floating Image")
                GroupedList {
                    ConfigTextArea {
                        id: floatingImageSourceField
                        Layout.fillWidth: true
                        fieldWidth: 430
                        buttonIcon: "imagesmode"
                        text: Translation.tr("Image source")
                        value: Config.options.overlay.floatingImage.imageSource
                        onValueChanged: {
                            floatingImageSourceDebounceTimer.restart();
                        }

                        Timer {
                            id: floatingImageSourceDebounceTimer
                            interval: 1000
                            repeat: false
                            onTriggered: {
                                Config.options.overlay.floatingImage.imageSource = floatingImageSourceField.value;
                            }
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Crosshair")

                Rectangle {
                    id: crosshairCard
                    Layout.fillWidth: true
                    implicitHeight: crosshairCol.implicitHeight + 28
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        id: crosshairCol
                        anchors { fill: parent; margins: 14 }
                        spacing: 8

                        ConfigTextArea {
                            id: crosshairCodeField
                            Layout.fillWidth: true
                            buttonIcon: "point_scan"
                            text: Translation.tr("Crosshair code")
                            placeholderText: Translation.tr("Crosshair code (in Valorant's format)")
                            value: Config.options.crosshair.code
                            onValueChanged: {
                                crosshairCodeDebounceTimer.restart();
                            }

                            Timer {
                                id: crosshairCodeDebounceTimer
                                interval: 1000
                                repeat: false
                                onTriggered: {
                                    Config.options.crosshair.code = crosshairCodeField.value;
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                Layout.leftMargin: 8
                                Layout.fillWidth: true
                                text: Translation.tr("Press Super+G to open the overlay and pin the crosshair")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                                wrapMode: Text.Wrap
                            }
                            RippleButtonWithIcon {
                                id: editorButton
                                Layout.fillWidth: true
                                Layout.rightMargin: 6
                                Layout.preferredHeight: 40
                                buttonRadius: Appearance.rounding.normal
                                materialIcon: "open_in_new"
                                mainText: Translation.tr("Open editor")
                                onClicked: {
                                    Qt.openUrlExternally(`https://www.vcrdb.net/builder?c=${Config.options.crosshair.code}`);
                                }
                            }
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "screenshot_frame_2"
            shape: MaterialShape.Shape.PuffyDiamond
            title: Translation.tr("Region selector (screen snipping/Google Lens)")

            ContentSubsection {
                title: Translation.tr("Hint target regions")
                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "select_window"
                        text: Translation.tr('Windows')
                        checked: Config.options.regionSelector.targetRegions.windows
                        onCheckedChanged: {
                            Config.options.regionSelector.targetRegions.windows = checked;
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "right_panel_open"
                        text: Translation.tr('Layers')
                        checked: Config.options.regionSelector.targetRegions.layers
                        onCheckedChanged: {
                            Config.options.regionSelector.targetRegions.layers = checked;
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "nearby"
                        text: Translation.tr('Content')
                        checked: Config.options.regionSelector.targetRegions.content
                        onCheckedChanged: {
                            Config.options.regionSelector.targetRegions.content = checked;
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Google Lens")

                GroupedList {
                    ConfigSelectionArray {
                        text: Translation.tr("Selection Type")
                        icon: "ink_selection"
                        currentValue: Config.options.search.imageSearch.useCircleSelection ? "circle" : "rectangles"
                        onSelected: newValue => {
                            Config.options.search.imageSearch.useCircleSelection = (newValue === "circle");
                        }
                        options: [
                            { icon: "activity_zone", value: "rectangles", displayName: Translation.tr("Rectangular selection") },
                            { icon: "gesture", value: "circle", displayName: Translation.tr("Circle to Search") }
                        ]
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Rectangular selection")
                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "point_scan"
                        text: Translation.tr("Show aim lines")
                        checked: Config.options.regionSelector.rect.showAimLines
                        onCheckedChanged: {
                            Config.options.regionSelector.rect.showAimLines = checked;
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Circle selection")

                GroupedList {
                    ConfigSpinBox {
                        icon: "eraser_size_3"
                        text: Translation.tr("Stroke width")
                        value: Config.options.regionSelector.circle.strokeWidth
                        from: 1
                        to: 20
                        stepSize: 1
                        onValueChanged: {
                            Config.options.regionSelector.circle.strokeWidth = value;
                        }
                    }

                    ConfigSpinBox {
                        icon: "screenshot_frame_2"
                        text: Translation.tr("Padding")
                        value: Config.options.regionSelector.circle.padding
                        from: 0
                        to: 100
                        stepSize: 5
                        onValueChanged: {
                            Config.options.regionSelector.circle.padding = value;
                        }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Annotation editor")

                GroupedList {
                    ConfigSelectionArray {
                        text: Translation.tr("Editor")
                        icon: "draw"
                        currentValue: ScreenshotAction.currentAnnotationBackend()
                        onSelected: newValue => {
                            Config.options.regionSelector.annotation.backend = newValue;
                            Config.options.regionSelector.annotation.useSatty = false;
                        }
                        options: [
                            { icon: "draw", value: "native", displayName: Translation.tr("Native (end4-pC)") },
                            { icon: "edit", value: "satty", displayName: "Satty" },
                            { icon: "brush", value: "swappy", displayName: "Swappy" }
                        ]
                    }
                    ConfigSelectionArray {
                        text: Translation.tr("Default tool")
                        icon: "stylus"
                        currentValue: Config.options.screenshotEditor.defaultTool
                        onSelected: newValue => {
                            Config.options.screenshotEditor.defaultTool = newValue;
                        }
                        options: [
                            { icon: "stylus", value: "pen", displayName: Translation.tr("Pen") },
                            { icon: "highlight", value: "highlighter", displayName: Translation.tr("Highlighter") },
                            { icon: "ink_eraser", value: "eraser", displayName: Translation.tr("Eraser") }
                        ]
                    }
                    ConfigSpinBox {
                        icon: "line_weight"
                        text: Translation.tr("Brush size")
                        value: Config.options.screenshotEditor.brushSize
                        from: 1
                        to: 32
                        stepSize: 1
                        onValueChanged: {
                            Config.options.screenshotEditor.brushSize = value;
                        }
                    }
                }
            }
        }


        ContentSection {
            icon: "web_asset"
            title: Translation.tr("Webapps")

            GroupedList {
                ConfigTextArea {
                    id: webappUrlField
                    Layout.fillWidth: true
                    fieldWidth: 320
                    fieldHeight: 64
                    multiline: true
                    buttonIcon: "language"
                    text: Translation.tr("Website URL")
                    placeholderText: Translation.tr("example.com (one per line)")
                    confirmButtonVisible: webappUrlField.value.trim() !== "" && !Webapps.busy
                    confirmButtonIcon: "add"
                    onConfirmClicked: {
                        Webapps.create(webappUrlField.value);
                        webappUrlField.value = "";
                    }
                }
            }

            StyledText {
                visible: Webapps.error !== ""
                Layout.fillWidth: true
                Layout.leftMargin: 8
                text: Translation.tr("Could not create: %1").arg(Webapps.error)
                color: Appearance.colors.colSubtext
                wrapMode: Text.Wrap
            }

            ContentSubsection {
                title: Translation.tr("Your webapps")
                visible: Webapps.items.length > 0

                GroupedList {
                    ColumnLayout {
                        spacing: 10

                        Repeater {
                            model: Webapps.items

                            delegate: RowLayout {
                                id: webappRow
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                Layout.rightMargin: 8
                                spacing: 12

                                Image {
                                    Layout.preferredWidth: 28
                                    Layout.preferredHeight: 28
                                    source: webappRow.modelData.icon.startsWith("/") ? "file://" + webappRow.modelData.icon : ""
                                    sourceSize: Qt.size(56, 56)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: webappRow.modelData.name
                                        color: Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: webappRow.modelData.url
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }

                                RippleButtonWithIcon {
                                    materialIcon: "open_in_new"
                                    mainText: Translation.tr("Open")
                                    onClicked: Webapps.open(webappRow.modelData.id)
                                }
                                RippleButtonWithIcon {
                                    materialIcon: "delete"
                                    mainText: Translation.tr("Remove")
                                    onClicked: Webapps.remove(webappRow.modelData.id)
                                }
                            }
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "buttons_alt"
            shape: MaterialShape.Shape.SoftBurst
            title: Translation.tr("Utility buttons")
            Layout.fillWidth: true
            visible: page.isUsed("utilButtons")

            GroupedList {
                Layout.fillWidth: true
                // Adaptive grid: 1 column on narrow panes, 2 on medium, 3 on wide.
                GridLayout {
                    Layout.fillWidth: true
                    columns: width > 900 ? 3 : (width > 560 ? 2 : 1)
                    columnSpacing: 4
                    rowSpacing: 4

                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "screenshot_region"
                        text: Translation.tr("Screen snip")
                        checked: barOptions.utilButtons.showScreenSnip
                        onCheckedChanged: { barOptions.utilButtons.showScreenSnip = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "colorize"
                        text: Translation.tr("Color picker")
                        checked: barOptions.utilButtons.showColorPicker
                        onCheckedChanged: { barOptions.utilButtons.showColorPicker = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "keyboard"
                        text: Translation.tr("Keyboard toggle")
                        checked: barOptions.utilButtons.showKeyboardToggle
                        onCheckedChanged: { barOptions.utilButtons.showKeyboardToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "mic"
                        text: Translation.tr("Mic toggle")
                        checked: barOptions.utilButtons.showMicToggle
                        onCheckedChanged: { barOptions.utilButtons.showMicToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "dark_mode"
                        text: Translation.tr("Dark/Light toggle")
                        checked: barOptions.utilButtons.showDarkModeToggle
                        onCheckedChanged: { barOptions.utilButtons.showDarkModeToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "speed"
                        text: Translation.tr("Performance Profile")
                        checked: barOptions.utilButtons.showPerformanceProfileToggle
                        onCheckedChanged: { barOptions.utilButtons.showPerformanceProfileToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "screen_record"
                        text: Translation.tr("Record Screen")
                        checked: barOptions.utilButtons.showScreenRecord
                        onCheckedChanged: { barOptions.utilButtons.showScreenRecord = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "speech_to_text"
                        text: Translation.tr("Speech to Text")
                        checked: barOptions.utilButtons.showSttToggle
                        onCheckedChanged: { barOptions.utilButtons.showSttToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "auto_awesome"
                        text: Translation.tr("Voice Assistant")
                        checked: barOptions.utilButtons.showVoiceAssistantToggle
                        onCheckedChanged: { barOptions.utilButtons.showVoiceAssistantToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "imagesmode"
                        text: Translation.tr("Wallpapers Toggle")
                        checked: barOptions.utilButtons.showWallpaperToggle
                        onCheckedChanged: { barOptions.utilButtons.showWallpaperToggle = checked }
                    }
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "ac_unit"
                        text: Translation.tr("Winter mode")
                        checked: barOptions.utilButtons.showWinterToggle
                        onCheckedChanged: { barOptions.utilButtons.showWinterToggle = checked }
                    }
                }
            }
        }
    }
}
