import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    property bool pendingReset: false

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "backup"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Backups")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Back up current config")
                    buttonIcon: "backup"
                    onClicked: ConfigBackups.exportBackup("manual")
                }
                // A bare Repeater has no measurable height inside GroupedList;
                // the wrapper keeps every backup row inside its own row.
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Repeater {
                        model: ConfigBackups.listBackups()
                        delegate: RippleButton {
                            required property string modelData
                            Layout.fillWidth: true
                            buttonText: modelData.split("/").pop()
                            buttonIcon: "restore"
                            onClicked: ConfigBackups.importBackup(modelData, true)
                        }
                    }
                }
            }
        }

        ContentSection {
            icon: "delete_forever"
            shape: MaterialShape.Shape.Circle
            title: Translation.tr("Reset")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Reset to defaults (backs up first)")
                    buttonIcon: "delete_forever"
                    onClicked: page.pendingReset = true
                }
            }
        }

        ContentSection {
            icon: "open_in_new"
            shape: MaterialShape.Shape.None
            title: Translation.tr("More")
            Layout.fillWidth: true
            GroupedList {
                Layout.fillWidth: true
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Open preset gallery")
                    buttonIcon: "open_in_new"
                    onClicked: Quickshell.execDetached(["xdg-open", "https://github.com/pctrade/end4-pCpresets"])
                }
                RippleButton {
                    Layout.fillWidth: true
                    buttonText: Translation.tr("Open keybind documentation")
                    buttonIcon: "open_in_new"
                    onClicked: Quickshell.execDetached(["xdg-open", `${Quickshell.env("HOME")}/.config/end4-pC/docs/keybinds.md`])
                }
            }
        }

        ContentSection {
            icon: "file_open"
            shape: MaterialShape.Shape.Slanted
            title: Translation.tr("Save paths")

            GroupedList {
                ConfigTextArea {
                    id: videoRecordPathField
                    Layout.fillWidth: true
                    fieldWidth: 250
                    buttonIcon: "video_file"
                    text: Translation.tr("Video Recording Path")
                    value: Config.options.screenRecord.savePath
                    onValueChanged: {
                        videoRecordPathDebounceTimer.restart();
                    }

                    Timer {
                        id: videoRecordPathDebounceTimer
                        interval: 600
                        repeat: false
                        onTriggered: {
                            Config.options.screenRecord.savePath = videoRecordPathField.value;
                        }
                    }
                }

                ConfigTextArea {
                    id: screenshotPathField
                    Layout.fillWidth: true
                    fieldWidth: 250
                    buttonIcon: "screenshot_monitor"
                    text: Translation.tr("Screenshot Path (leave empty to just copy)")
                    value: Config.options.screenSnip.savePath
                    onValueChanged: {
                        screenshotPathDebounceTimer.restart();
                    }

                    Timer {
                        id: screenshotPathDebounceTimer
                        interval: 600
                        repeat: false
                        onTriggered: {
                            Config.options.screenSnip.savePath = screenshotPathField.value;
                        }
                    }
                }
            }
        }
    }

    Popup {
        id: resetDialog
        // Default alias parenting would attach the modal to the page's tall
        // content column; anchor it to the window overlay instead.
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(420, parent.width - 40)
        height: 190
        modal: true
        onClosed: page.pendingReset = false

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 16
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Reset all settings to defaults? A backup will be created first.")
                wrapMode: Text.WordWrap
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Button {
                    Layout.fillWidth: true
                    text: Translation.tr("Cancel")
                    onClicked: resetDialog.close()
                }
                Button {
                    Layout.fillWidth: true
                    text: Translation.tr("Reset")
                    onClicked: {
                        ConfigBackups.resetToDefaults(true);
                        resetDialog.close();
                    }
                }
            }
        }
    }

    Connections {
        target: ConfigBackups
        function onBackupCreated(path) { ConfigBackups.backupsChanged(); }
        function onBackupRestored(path) { ConfigBackups.backupsChanged(); }
        function onResetDone() { ConfigBackups.backupsChanged(); }
    }

    Component.onCompleted: {
        if (page.pendingReset) resetDialog.open();
    }
    onPendingResetChanged: if (pendingReset) resetDialog.open()
}
