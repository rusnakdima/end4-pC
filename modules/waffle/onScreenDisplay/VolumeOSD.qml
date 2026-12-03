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
    value: hasOverride ? GlobalStates.osdVolumeOverride : (Audio.sink?.audio.volume ?? 0)

    Connections {
        // Listen to volume changes
        target: Audio.sink?.audio ?? null
        function onVolumeChanged() {
            if (Audio.ready)
                root.timer.restart();
        }
        function onMutedChanged() {
            if (Audio.ready)
                root.timer.restart();
        }
    }
}
