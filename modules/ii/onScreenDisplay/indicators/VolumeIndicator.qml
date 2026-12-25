import qs
import qs.services
import qs.modules.common
import QtQuick
import qs.modules.ii.onScreenDisplay

OsdValueIndicator {
    id: osdValues
    readonly property bool hasOverride: GlobalStates.osdVolumeOverride >= 0
    to: Audio.maxVolume
    // Read the same pactl-backed level the sliders write and display. The
    // PipeWire PwNode volume lags behind device writes by up to a couple of
    // seconds, which made the OSD show a stale value while the slider moved.
    value: hasOverride ? GlobalStates.osdVolumeOverride : Audio.value
    icon: (hasOverride ? GlobalStates.osdVolumeMutedOverride : Audio.outputMuted)
        ? "volume_off" : "volume_up"
    name: GlobalStates.osdVolumeDeviceName !== ""
        ? Translation.tr("Volume") + " · " + GlobalStates.osdVolumeDeviceName
        : Translation.tr("Volume")
}
