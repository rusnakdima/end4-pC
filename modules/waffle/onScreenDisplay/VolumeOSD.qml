import QtQuick
import qs
import qs.services
import qs.modules.waffle.looks

OSDValue {
    id: root
    readonly property bool hasOverride: GlobalStates.osdVolumeOverride >= 0
    iconName: hasOverride
        ? (GlobalStates.osdVolumeMutedOverride ? "speaker-mute" : "speaker")
        : WIcons.volumeIcon
    value: hasOverride ? GlobalStates.osdVolumeOverride : Audio.value

    Connections {
        // Listen to the pactl-backed volume state, matching the sliders.
        target: Audio
        function onValueChanged() {
            if (Audio.ready)
                root.timer.restart();
        }
        function onOutputMutedChanged() {
            if (Audio.ready)
                root.timer.restart();
        }
    }
}
