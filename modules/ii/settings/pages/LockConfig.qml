import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    forceWidth: true


    ColumnLayout {
        id: mainLayout
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "lock"
            title: Translation.tr("Lock screen")
            shape: MaterialShape.Shape.Pentagon

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "water_drop"
                    text: Translation.tr("Use Hyprlock (instead of Quickshell)")
                    checked: Config.options.lock.useHyprlock
                    onCheckedChanged: { Config.options.lock.useHyprlock = checked }
                }
                ConfigSwitch {
                    buttonIcon: "account_circle"
                    text: Translation.tr("Launch on startup")
                    checked: Config.options.lock.launchOnStartup
                    onCheckedChanged: { Config.options.lock.launchOnStartup = checked }
                }
                ConfigSwitch {
                    buttonIcon: "widgets"
                    enabled: WM.compositor !== "niri"
                    text: Translation.tr("Show Widgets")
                    checked: Config.options.lock.showWidgets
                    onCheckedChanged: { Config.options.lock.showWidgets = checked }
                }
                ConfigSwitch {
                    buttonIcon: "tools_installation_kit"
                    text: Translation.tr("Show Toolbars")
                    checked: Config.options.lock.showToolbars
                    onCheckedChanged: { Config.options.lock.showToolbars = checked }
                }
                ConfigSwitch {
                    buttonIcon: "switch_account"
                    text: Translation.tr("Show Switch user button")
                    checked: Config.options.lock.showSwitchUser
                    onCheckedChanged: { Config.options.lock.showSwitchUser = checked }
                }
                ConfigSwitch {
                    buttonIcon: "group"
                    enabled: Config.options.lock.showSwitchUser
                    text: Translation.tr("Show all accounts")
                    checked: Config.options.lock.showAllAccounts
                    onCheckedChanged: { Config.options.lock.showAllAccounts = checked }
                }
                ConfigSwitch {
                    buttonIcon: "music_note"
                    enabled: Config.options.lock.showToolbars
                    text: Translation.tr("Show media player info")
                    checked: Config.options.lock.showMedia
                    onCheckedChanged: { Config.options.lock.showMedia = checked }
                }
            }

            ContentSubsection {
                title: Translation.tr("Security")
                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "settings_power"
                        text: Translation.tr("Require password to power off/restart")
                        checked: Config.options.lock.security.requirePasswordToPower
                        onCheckedChanged: { Config.options.lock.security.requirePasswordToPower = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "key_vertical"
                        text: Translation.tr("Also unlock keyring")
                        checked: Config.options.lock.security.unlockKeyring
                        onCheckedChanged: { Config.options.lock.security.unlockKeyring = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "passkey"
                        text: Translation.tr("Sign in with TPM PIN")
                        checked: Config.options.lock.security.pin.enabled
                        onCheckedChanged: { Config.options.lock.security.pin.enabled = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "smartphone"
                        text: Translation.tr("Request phone approval (F8)")
                        enabled: phoneService.loaded
                        checked: phoneService.loaded && Config.options.lock.security.phoneUnlock
                        onUserToggled: value => Config.options.lock.security.phoneUnlock = value

                        FileView {
                            id: phoneService
                            path: "/etc/pam.d/end4-phone"
                            printErrors: false
                            watchChanges: true
                            onFileChanged: reload()
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "bluetooth_searching"
                        text: Translation.tr("Request approval when your phone is nearby")
                        enabled: phoneService.loaded && Config.options.lock.security.phoneUnlock && phoneAddress.loaded
                            && !Config.options.lock.security.phoneHandsFree
                        checked: enabled && Config.options.lock.security.phoneProximity
                        onUserToggled: value => Config.options.lock.security.phoneProximity = value

                        FileView {
                            id: phoneAddress
                            path: Quickshell.env("HOME") + "/.config/end4-phone/address"
                            printErrors: false
                            watchChanges: true
                            onFileChanged: reload()
                        }
                    }
                    ConfigSwitch {
                        buttonIcon: "lock_open"
                        text: Translation.tr("Hands-free unlock with authenticated phone")
                        enabled: Config.options.lock.security.phoneUnlock && phoneAddress.loaded && beaconService.loaded
                        checked: enabled && Config.options.lock.security.phoneHandsFree
                        onUserToggled: value => Config.options.lock.security.phoneHandsFree = value

                        FileView {
                            id: beaconService
                            path: "/etc/pam.d/end4-beacon"
                            printErrors: false
                            watchChanges: true
                            onFileChanged: reload()
                        }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                    text: !phoneService.loaded ? Translation.tr("Phone approval requires the end4-phone PAM service.")
                        : !phoneAddress.loaded ? Translation.tr("Set up a phone address for proximity requests. Press F8 for manual approval.")
                        : Config.options.lock.security.phoneHandsFree ? Translation.tr("Hands-free unlock replaces automatic approval prompts. Press F8 for manual approval.")
                        : Translation.tr("Once per lock, request biometric approval when your phone is within about 1 m after calibration. Press F8 to request it manually.")
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                    text: !beaconService.loaded ? Translation.tr("Hands-free unlock requires the end4-beacon PAM service.")
                        : Translation.tr("Distance is approximate. Anyone at this PC can use it while your phone is nearby, even immediately after you lock it.")
                }
            }

            ContentSubsection {
                title: Translation.tr("Lock when you leave")
                GroupedList {
                    ConfigSwitch {
                        id: awaySwitch
                        buttonIcon: "lock"
                        text: Translation.tr("Lock when your phone moves away")
                        enabled: phoneAddress.loaded && !Config.options.lock.useHyprlock
                        checked: enabled && Config.options.lock.security.phoneAwayLock
                        onUserToggled: value => Config.options.lock.security.phoneAwayLock = value
                    }
                    ConfigSpinBox {
                        icon: "timer"
                        enabled: awaySwitch.checked
                        text: Translation.tr("Away delay (seconds)")
                        from: 5; to: 120; stepSize: 1
                        value: Config.options.lock.security.phoneAwayDelay
                        onValueModified: Config.options.lock.security.phoneAwayDelay = value
                    }
                    ConfigSpinBox {
                        icon: "bluetooth_disabled"
                        enabled: awaySwitch.checked
                        text: Translation.tr("Signal loss delay (seconds)")
                        from: 5; to: 120; stepSize: 1
                        value: Config.options.lock.security.phoneLossDelay
                        onValueModified: Config.options.lock.security.phoneLossDelay = value
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    wrapMode: Text.Wrap
                    text: Config.options.lock.useHyprlock ? Translation.tr("Switch to the Quickshell lock screen to use this feature.")
                        : !phoneAddress.loaded ? Translation.tr("Set up a phone address to use away locking.")
                        : Translation.tr("Arms only after your phone is detected nearby. The Bluetooth signal estimates when you move beyond 1–2 m. If the signal disappears, including when Bluetooth is off, the signal loss delay applies.")
                }
            }

            ContentSubsection {
                title: Translation.tr("Style: General")
                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "center_focus_weak"
                        text: Translation.tr("Center clock")
                        checked: Config.options.lock.centerClock
                        onCheckedChanged: { Config.options.lock.centerClock = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "info"
                        text: Translation.tr('Show "Locked" text')
                        checked: Config.options.lock.showLockedText
                        onCheckedChanged: { Config.options.lock.showLockedText = checked }
                    }
                    ConfigSwitch {
                        buttonIcon: "shapes"
                        text: Translation.tr("Use varying shapes for password characters")
                        checked: Config.options.lock.materialShapeChars
                        onCheckedChanged: { Config.options.lock.materialShapeChars = checked }
                    }
                }
            }

            ContentSubsection {
                title: Translation.tr("Style: Blurred")
                GroupedList {
                    ConfigSwitch {
                        buttonIcon: "blur_on"
                        text: Translation.tr("Enable blur")
                        checked: Config.options.lock.blur.enable
                        onCheckedChanged: { Config.options.lock.blur.enable = checked }
                    }
                    ConfigSpinBox {
                        icon: "deblur"
                        text: Translation.tr("Samples")
                        value: Config.options.lock.blur.size
                        from: 20; to: 200; stepSize: 10
                        onValueChanged: { Config.options.lock.blur.size = value }
                    }
                    ConfigSpinBox {
                        icon: "loupe"
                        text: Translation.tr("Extra wallpaper zoom (%)")
                        value: Config.options.lock.blur.extraZoom * 100
                        from: 1; to: 150; stepSize: 2
                        onValueChanged: { Config.options.lock.blur.extraZoom = value / 100 }
                    }
                }
            }
        }
    }
}
