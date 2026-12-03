import qs
import qs.services
import qs.modules.common
import QtQuick
import qs.modules.ii.onScreenDisplay

OsdValueIndicator {
    id: osdValues
    readonly property bool hasOverride: GlobalStates.osdVolumeOverride >= 0
    to: Audio.maxVolume
    value: hasOverride ? GlobalStates.osdVolumeOverride : (Audio.sink?.audio.volume ?? 0)
    icon: (hasOverride ? GlobalStates.osdVolumeMutedOverride : (Audio.sink?.audio.muted ?? false))
        ? "volume_off" : "volume_up"
    name: GlobalStates.osdVolumeDeviceName !== ""
        ? Translation.tr("Volume") + " · " + GlobalStates.osdVolumeDeviceName
        : Translation.tr("Volume")
}
