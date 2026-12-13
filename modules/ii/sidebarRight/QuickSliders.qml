import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower

Rectangle {
    id: root
    WindowGlass {
        anchors.fill: parent
        glassEnabled: (parent?.color.a ?? 0) > 0
        cardRadius: parent?.radius ?? 0
        tint: parent?.color ?? 'transparent'
    }

    property var screen: root.QsWindow.window?.screen
    property var brightnessMonitor: Brightness.getMonitorForScreen(screen)

    // One plain 0..1 brightness value for every kind of monitor. A screen
    // with DDC/CI or a sysfs backlight uses its native control. A screen with
    // neither uses its software dim layer first (1 -> 0.5), then gamma below
    // that (0.5 -> 0). That is the same order Brightness.increaseBrightness /
    // decreaseBrightness use for the corner wheel and the keyboard/IPC steps,
    // so the slider and the zones always move the same screen by the same
    // amount instead of disagreeing once dimming starts. These live on the
    // root Rectangle: the Loader below reads them as `root.displayBrightness`,
    // and a property declared on the Column is not visible there.
    property real displayBrightness: {
        const monitor = root.brightnessMonitor;
        if (!monitor) return 1;
        if (!monitor.isSoftware) return monitor.brightness;
        const lower = Hyprsunset.gammaLowerLimit;
        const dim = monitor.brightness ?? 1;
        // Once the dim layer is exhausted the remaining range is gamma.
        if (dim <= 0)
            return Math.max(0, Math.min(0.5,
                (Hyprsunset.gamma - lower) / (100 - lower) * 0.5));
        return 0.5 + Math.min(1, dim) * 0.5;
    }

    function setNativeBrightness(value): void {
        // Hardware level only. Gamma is an independent control (keys
        // raise it first below 100); resetting it here destroyed the
        // user's gamma whenever the slider merely moved.
        root.brightnessMonitor?.setBrightness(value);
    }

    function setSoftwareBrightness(value): void {
        value = Math.max(0, Math.min(1, value));
        const lower = Hyprsunset.gammaLowerLimit;
        if (value >= 0.5) {
            if (Hyprsunset.gamma !== 100) Hyprsunset.setGamma(100);
            root.brightnessMonitor?.setBrightness((value - 0.5) / 0.5);
        } else {
            root.brightnessMonitor?.setBrightness(0);
            Hyprsunset.setGamma(lower + (value / 0.5) * (100 - lower));
        }
    }

    implicitWidth: contentItem.implicitWidth + root.horizontalPadding * 2
    implicitHeight: contentItem.implicitHeight + root.verticalPadding * 2
    radius: Appearance.rounding.normal
    color: Appearance.colors.colLayer1
    // Same hairline as the settings spoiler blocks, so a collapsible card
    // reads as the same kind of block wherever it is.
    border.width: 1
    border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
    property real verticalPadding: 4
    property real horizontalPadding: 12

    // Spoiler state, stored with the sidebar's other view state (see
    // Persistent.states.sidebar.notifications). A Column ignores invisible
    // children, so hiding the four sliders collapses contentItem - and with
    // it this card's implicitHeight - down to the header row alone.
    readonly property bool collapsed: Persistent.states.sidebar.sliders.collapsed

    Column {
        id: contentItem
        anchors {
            fill: parent
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
            topMargin: root.verticalPadding
            bottomMargin: root.verticalPadding
        }

        CollapsibleSectionHeader {
            anchors {
                left: parent.left
                right: parent.right
            }
            headerIcon: "tune"
            title: Translation.tr("Sliders")
            collapsed: root.collapsed
            // The header only reports the tap; the state is written here so
            // the Persistent binding is never broken by the child.
            onCollapseToggled: Persistent.states.sidebar.sliders.collapsed = !Persistent.states.sidebar.sliders.collapsed
        }

        Loader {
            anchors {
                left: parent.left
                right: parent.right
            }
            visible: active && !root.collapsed
            active: Config.options.sidebar.quickSliders.showBrightness
            sourceComponent: QuickSlider {
                materialSymbol: "brightness_medium"
                secondaryMaterialSymbol: "wb_twilight"
                value: root.displayBrightness
                tooltipContent: `${Math.round(root.displayBrightness * 100)}%`
                    + (root.brightnessMonitor?.isSoftware ? " · " + Translation.tr("Software") : "")
                onMoved: {
                    if (root.brightnessMonitor?.isSoftware)
                        root.setSoftwareBrightness(value);
                    else
                        root.setNativeBrightness(value);
                }
            }
        }

        Loader {
            anchors { left: parent.left; right: parent.right }
            visible: active && !root.collapsed
            active: Config.options.sidebar.quickSliders.showVolume
            sourceComponent: QuickSlider {
                materialSymbol: "volume_up"
                to: Audio.maxVolume
                usePercentTooltip: false
                tooltipContent: `${Math.round(value * 100)}%`
                value: Audio.value
                onMoved: Audio.setOutputVolume(value)
            }
        }

        Loader {
            anchors { left: parent.left; right: parent.right }
            visible: active && !root.collapsed
            sourceComponent: QuickSlider {
                materialSymbol: "mic"
                to: Audio.maxVolume
                usePercentTooltip: false
                tooltipContent: `${Math.round(value * 100)}%`
                value: Audio.inputValue
                onMoved: Audio.setInputVolume(value)
            }
        }

        Loader {
            anchors {
                left: parent.left
                right: parent.right
            }
            visible: active && !root.collapsed
            // Hidden without the device as well as without the flag: the level
            // lives in sysfs, and there is nothing to slide when it is absent.
            active: Config.options.sidebar.quickSliders.showKeyboardBrightness && Brightness.kbMonitor.available
            sourceComponent: QuickSlider {
                materialSymbol: "keyboard"
                // kbMonitor speaks 0..100, the slider speaks 0..1.
                value: Brightness.kbMonitor.brightnessPercent / 100
                tooltipContent: `${Brightness.kbMonitor.brightnessPercent}%`
                onMoved: Brightness.kbMonitor.set(Math.round(value * 100))
            }
        }
    }

    component QuickSlider: StyledSlider {
        id: quickSlider
        required property string materialSymbol
        property string secondaryMaterialSymbol
        configuration: StyledSlider.Configuration.M
        stopIndicatorValues: []
        dividerValues: secondaryMaterialSymbol.length > 0 ? [secondaryIcon.iconLocation] : []
        
        MaterialSymbol {
            id: icon
            property bool nearFull: quickSlider.value >= 0.9
            anchors {
                verticalCenter: quickSlider.verticalCenter
                right: nearFull ? quickSlider.handle.right : quickSlider.right
                rightMargin: nearFull ? 14 : 8
            }
            iconSize: 20
            color: nearFull ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
            text: quickSlider.materialSymbol

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
            Behavior on anchors.rightMargin {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        MaterialSymbol {
            id: secondaryIcon
            visible: secondaryMaterialSymbol.length > 0
            property real iconLocation: 0.3
            property bool nearIcon: iconLocation - quickSlider.value <= 0.1 && iconLocation - quickSlider.value > (quickSlider.handleWidth + 8 - 14) / quickSlider.effectiveDraggingWidth
            anchors {
                verticalCenter: quickSlider.verticalCenter
                right: nearIcon ? quickSlider.handle.right : quickSlider.right
                rightMargin: nearIcon ? 14 : (1 - iconLocation) * quickSlider.effectiveDraggingWidth + quickSlider.rightPadding + 8
            }
            iconSize: 20
            color: quickSlider.value >= iconLocation - 0.1 ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
            text: secondaryMaterialSymbol

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }
    }
}
