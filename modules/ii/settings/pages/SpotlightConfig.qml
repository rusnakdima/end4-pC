import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    readonly property var searchOptions: Config.options.search
    id: page
    forceWidth: true

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "search"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Spotlight")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigTextArea {
                    text: Translation.tr("Search engine URL")
                    value: Config.options.search.engineBaseUrl
                    onValueChanged: Config.options.search.engineBaseUrl = value
                }
                ConfigTextArea {
                    text: Translation.tr("Web search prefix")
                    value: Config.options.search.prefix.webSearch
                    onValueChanged: Config.options.search.prefix.webSearch = value
                }
                ConfigSwitch {
                    buttonIcon: "content_copy"
                    text: Translation.tr("Clipboard prefix")
                    checked: Config.options.search.prefix.clipboard === ";"
                    onCheckedChanged: Config.options.search.prefix.clipboard = checked ? ";" : ""
                }
                ConfigSwitch {
                    buttonIcon: "bolt"
                    text: Translation.tr("Sloppy clipboard search")
                    checked: Config.options.search.sloppy
                    onCheckedChanged: Config.options.search.sloppy = checked
                }
                ConfigSwitch {
                    buttonIcon: "visibility"
                    text: Translation.tr("Clipboard preview popup")
                    checked: Config.options.search.clipboardPreviewPopup
                    onCheckedChanged: Config.options.search.clipboardPreviewPopup = checked
                }
            }
        }

        ContentSection {
            icon: "keyboard"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Cheatsheet")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigSwitch {
                    buttonIcon: "dark_mode"
                    text: Translation.tr("Use macOS symbols")
                    checked: Config.options.cheatsheet.useMacSymbol
                    onCheckedChanged: Config.options.cheatsheet.useMacSymbol = checked
                }
                ConfigSwitch {
                    buttonIcon: "splitscreen"
                    text: Translation.tr("Split buttons")
                    checked: Config.options.cheatsheet.splitButtons
                    onCheckedChanged: Config.options.cheatsheet.splitButtons = checked
                }
                ConfigSwitch {
                    buttonIcon: "mouse"
                    text: Translation.tr("Use mouse symbols")
                    checked: Config.options.cheatsheet.useMouseSymbol
                    onCheckedChanged: Config.options.cheatsheet.useMouseSymbol = checked
                }
                ConfigSwitch {
                    buttonIcon: "keyboard"
                    text: Translation.tr("Use Fn symbols")
                    checked: Config.options.cheatsheet.useFnSymbol
                    onCheckedChanged: Config.options.cheatsheet.useFnSymbol = checked
                }
                ConfigTextArea {
                    Layout.fillWidth: true
                    buttonIcon: "keyboard"
                    fieldWidth: 100
                    text: Translation.tr("Super key")
                    value: Config.options.cheatsheet.superKey
                    onValueChanged: Config.options.cheatsheet.superKey = value
                }
                ConfigSpinBox {
                    icon: "text_fields"
                    text: Translation.tr("Key font size")
                    value: Config.options.cheatsheet.fontSize.key
                    from: 0; to: 32
                    onValueChanged: Config.options.cheatsheet.fontSize.key = value
                }
                ConfigSpinBox {
                    icon: "format_size"
                    text: Translation.tr("Comment font size")
                    value: Config.options.cheatsheet.fontSize.comment
                    from: 0; to: 32
                    onValueChanged: Config.options.cheatsheet.fontSize.comment = value
                }
            }
        }

        ContentSection {
            icon: "apps"
            shape: MaterialShape.Shape.Square
            title: Translation.tr("Launcher")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigRow {
                    StyledText { text: Translation.tr("Pinned apps") }
                    StyledText { text: String(Config.options.launcher.pinnedApps.length) }
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Unpin all apps")
                    buttonIcon: "delete_sweep"
                    enabled: Config.options.launcher.pinnedApps.length > 0
                    onClicked: {
                        const pinned = Array.from(Config.options.launcher.pinnedApps);
                        for (const appId of pinned) LauncherApps.togglePin(appId);
                    }
                }
            }
        }

        ContentSection {
            icon: "content_copy"
            shape: MaterialShape.Shape.None
            title: Translation.tr("Clipboard history")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                ConfigRow {
                    StyledText { text: Translation.tr("Entries") }
                    StyledText { text: String(Cliphist.entries.length) }
                }
                ConfigRow {
                    StyledText { text: Translation.tr("Pinned") }
                    StyledText { text: String(Config.options.search.clipboardPins.length) }
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Clear clipboard history")
                    buttonIcon: "delete_sweep"
                    onClicked: Cliphist.wipe()
                }
            }
        }

        ContentSection {
            icon: "search"
            shape: MaterialShape.Shape.Cookie6Sided
            title: Translation.tr("Search")

            GroupedList {
                ConfigSwitch {
                    text: Translation.tr("Use Levenshtein distance-based algorithm instead of fuzzy")
                    checked: searchOptions.sloppy
                    onCheckedChanged: {
                        searchOptions.sloppy = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "preview"
                    text: Translation.tr("Show clipboard preview popups")
                    checked: searchOptions.clipboardPreviewPopup
                    onCheckedChanged: {
                        searchOptions.clipboardPreviewPopup = checked;
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Prefixes")

                GroupedList {
                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "bolt"
                            fieldWidth: 100
                            text: Translation.tr("Action")
                            value: searchOptions.prefix.action
                            onValueChanged: {
                                searchOptions.prefix.action = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "content_paste"
                            fieldWidth: 100
                            text: Translation.tr("Clipboard")
                            value: searchOptions.prefix.clipboard
                            onValueChanged: {
                                searchOptions.prefix.clipboard = value;
                            }
                        }
                    }

                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "mood"
                            fieldWidth: 100
                            text: Translation.tr("Emojis")
                            value: searchOptions.prefix.emojis
                            onValueChanged: {
                                searchOptions.prefix.emojis = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "emoji_symbols"
                            fieldWidth: 100
                            text: Translation.tr("Icons")
                            value: searchOptions.prefix.symbols
                            onValueChanged: {
                                searchOptions.prefix.symbols = value;
                            }
                        }
                    }

                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "terminal"
                            fieldWidth: 100
                            text: Translation.tr("Shell command")
                            value: searchOptions.prefix.shellCommand
                            onValueChanged: {
                                searchOptions.prefix.shellCommand = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            fieldWidth: 100
                            buttonIcon: "travel_explore"
                            text: Translation.tr("Web search")
                            value: searchOptions.prefix.webSearch
                            onValueChanged: {
                                searchOptions.prefix.webSearch = value;
                            }
                        }
                    }

                    ConfigRow {
                        uniform: true
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "apps"
                            fieldWidth: 100
                            text: Translation.tr("Apps")
                            value: searchOptions.prefix.app
                            onValueChanged: {
                                searchOptions.prefix.app = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "keyboard_command_key"
                            fieldWidth: 100
                            text: Translation.tr("Keybinds")
                            value: searchOptions.prefix.keybinds
                            onValueChanged: {
                                searchOptions.prefix.keybinds = value;
                            }
                        }
                        ConfigTextArea {
                            Layout.fillWidth: true
                            buttonIcon: "calculate"
                            fieldWidth: 100
                            text: Translation.tr("Math")
                            value: searchOptions.prefix.math
                            onValueChanged: {
                                searchOptions.prefix.math = value;
                            }
                        }
                    }
                }
            }
            ContentSubsection {
                title: Translation.tr("Web search")

                GroupedList {
                    ConfigTextArea {
                        id: baseUrlField
                        Layout.fillWidth: true
                        fieldWidth: 320
                        buttonIcon: "travel_explore"
                        text: Translation.tr("Base URL")
                        value: searchOptions.engineBaseUrl
                        onValueChanged: {
                            baseUrlDebounceTimer.restart();
                        }

                        Timer {
                            id: baseUrlDebounceTimer
                            interval: 600
                            repeat: false
                            onTriggered: {
                                searchOptions.engineBaseUrl = baseUrlField.value;
                            }
                        }
                    }
                }
            }
        }
    }
}
