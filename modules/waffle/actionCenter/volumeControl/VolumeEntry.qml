import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.waffle.looks
import qs.modules.waffle.actionCenter

RowLayout {
    id: root
    required property PwNode node
    // Bounds the per-stream device popup is clamped to (set by the sound panel)
    property Item clampItem: null
    property alias icon: iconButton.iconName
    property alias monochrome: iconButton.monochrome
    monochrome: false

    PwObjectTracker { // Necessary for useful info to be present in 'node'
        objects: [root.node]
    }

    // Live level for the meter. Gated on visibility; never monitor a peak
    // detector's own capture stream (a self-feeding recreate loop).
    PwNodePeakMonitor {
        id: peakMonitor
        node: root.node
        enabled: root.visible && !Audio.isPeakMonitorNode(root.node)
    }

    WPanelIconButton {
        id: iconButton
        iconName: WIcons.audioAppIcon(root.node)
        onClicked: root.node.audio.muted = !root.node?.audio.muted

        FluentIcon {
            id: muteIcon
            visible: root.node?.audio.muted ?? false
            anchors {
                bottom: parent.bottom
                right: parent.right
                margins: -1
            }
            implicitSize: 16
            icon: "speaker-mute"
        }

        WToolTip {
            extraVisibleCondition: iconButton.shouldShowTooltip
            text: Audio.appNodeDisplayName(root.node)
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.rightMargin: 10
        spacing: 2

        WSlider {
            Layout.fillWidth: true
            from: 0
            to: Audio.maxVolume
            value: Math.min(Audio.maxVolume, root.node?.audio.volume ?? 0)
            onMoved: root.node.audio.volume = Math.min(Audio.maxVolume, Math.max(0, value))
        }

        // Level meter under the slider (pavucontrol convention)
        VolumeLevelMeter {
            Layout.fillWidth: true
            peak: peakMonitor.peak
            muted: root.node?.audio.muted ?? false
        }
    }

    StreamDeviceSelector {
        Layout.alignment: Qt.AlignVCenter
        node: root.node
        clampItem: root.clampItem
        maximumWidth: 110
    }
}
