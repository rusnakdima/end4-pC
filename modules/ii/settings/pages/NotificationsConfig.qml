import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "notifications"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Notifications")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSelectionArray {
                    text: Translation.tr("Position")
                    icon: "north_east"
                    currentValue: Config.options.notifications.position
                    options: [
                        { displayName: Translation.tr("Top left"), icon: "north_west", value: "top_left" },
                        { displayName: Translation.tr("Top center"), icon: "north", value: "top_center" },
                        { displayName: Translation.tr("Top right"), icon: "north_east", value: "top_right" },
                        { displayName: Translation.tr("Bottom left"), icon: "south_west", value: "bottom_left" },
                        { displayName: Translation.tr("Bottom center"), icon: "south", value: "bottom_center" },
                        { displayName: Translation.tr("Bottom right"), icon: "south_east", value: "bottom_right" }
                    ]
                    onSelected: newValue => Config.options.notifications.position = newValue
                }

                ConfigSpinBox {
                    text: Translation.tr("Minimum display time (seconds)")
                    value: Math.round(Config.options.notifications.timeout / 1000)
                    from: 1
                    to: 120
                    onValueModified: {
                        const next = Math.round(value * 1000);
                        if (next !== Config.options.notifications.timeout)
                            Config.options.notifications.timeout = next;
                    }
                }

                ConfigSwitch {
                    buttonIcon: "markunread"
                    text: Translation.tr("Show unread count in the bar")
                    checked: Config.options.bar.indicators.notifications.showUnreadCount
                    onCheckedChanged: Config.options.bar.indicators.notifications.showUnreadCount = checked
                }

                ConfigSwitch {
                    buttonIcon: "auto_delete"
                    text: Translation.tr("Stop notification daemons that conflict with the shell")
                    checked: Config.options.conflictKiller.autoKillNotificationDaemons
                    onCheckedChanged: Config.options.conflictKiller.autoKillNotificationDaemons = checked
                }
            }
        }

        ContentSection {
            icon: "notifications_off"
            shape: MaterialShape.Shape.Bun
            title: Translation.tr("Do Not Disturb")
            Layout.fillWidth: true

            GroupedList {
                Layout.fillWidth: true

                ConfigSwitch {
                    buttonIcon: "notifications_off"
                    text: Translation.tr("Silence notifications")
                    checked: Notifications.silent
                    onCheckedChanged: Notifications.silent = checked
                }

                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "done_all"
                    buttonText: Translation.tr("Mark all as read")
                    onClicked: Notifications.markAllRead()
                }

                RippleButton {
                    Layout.fillWidth: true
                    buttonIcon: "delete_sweep"
                    buttonText: Translation.tr("Dismiss all notifications")
                    onClicked: Notifications.discardAllNotifications()
                }
            }
        }
    }
}
