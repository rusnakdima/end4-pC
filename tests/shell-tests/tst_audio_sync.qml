import QtQuick
import QtTest
import Quickshell.Services.Pipewire
import qs.services

/**
 * The quick sliders read PipeWire PwNodes while the Devices panel reads pactl.
 * Both must resolve the same default devices: a node that is not bound reports
 * volume 0 and silently drops writes, and a default source stuck at null makes
 * the microphone slider dead.
 */
TestCase {
    id: testCase
    name: "AudioSync"
    when: true

    function waitForPipewire(): void {
        for (let i = 0; i < 60 && Pipewire.nodes.values.length === 0; ++i) wait(100);
    }

    function test_default_sink_is_bound_and_reports_volume() {
        waitForPipewire();
        if (Pipewire.nodes.values.length === 0) return; // no PipeWire in this environment
        for (let i = 0; i < 30 && !AudioDevices.ready; ++i) wait(100);
        for (let i = 0; i < 20 && (!Audio.sink || !Audio.sink.ready); ++i) wait(100);
        verify(Audio.sink !== null, "default output node is null");
        verify(Audio.sink.ready, "default output node is not bound");
        const pactlSink = AudioDevices.sink(AudioDevices.defaultSinkName);
        if (pactlSink) {
            verify(Math.abs(Audio.value - pactlSink.volume / 100) < 0.06,
                "PipeWire volume " + Audio.value + " does not match pactl volume "
                + (pactlSink.volume / 100));
        }
    }

    function test_default_source_resolves() {
        waitForPipewire();
        if (Pipewire.nodes.values.length === 0) return;
        for (let i = 0; i < 30 && !AudioDevices.ready; ++i) wait(100);
        for (let i = 0; i < 20 && !Audio.source; ++i) wait(100);
        verify(Audio.source !== null, "default input node is null");
    }

    function test_device_state_comes_from_pactl_for_any_device() {
        waitForPipewire();
        if (Pipewire.nodes.values.length === 0) return;
        for (let i = 0; i < 30 && !AudioDevices.ready; ++i) wait(100);
        const sink = AudioDevices.sink(AudioDevices.defaultSinkName);
        if (!sink) return;
        verify(Math.abs(Audio.value - sink.volume / 100) < 0.02,
            "shell output volume " + Audio.value + " != pactl " + (sink.volume / 100));
        verify(Audio.outputMuted === sink.mute, "shell output mute does not match pactl");
        const source = AudioDevices.source(AudioDevices.defaultSourceName);
        if (source) {
            verify(Math.abs(Audio.inputValue - source.volume / 100) < 0.02,
                "shell input volume does not match pactl");
            verify(Audio.inputMuted === source.mute, "shell input mute does not match pactl");
        }
        // The default device is resolved by pactl name, not a device-name
        // pattern, so it works for ALSA/USB/HDMI/Bluetooth alike.
        verify(Audio.deviceNodeByName(AudioDevices.defaultSinkName, true) !== null,
            "default device has no matching PipeWire node");
    }

    function test_device_write_path_reaches_the_server() {
        waitForPipewire();
        if (Pipewire.nodes.values.length === 0) return;
        for (let i = 0; i < 30 && !AudioDevices.ready; ++i) wait(100);
        const name = AudioDevices.defaultSinkName;
        if (!name) return;
        const original = AudioDevices.sink(name)?.volume ?? -1;
        if (original < 0) return;
        // PwNodeAudio.volume is silently dropped on a device-routed sink.
        // Only the pactl-backed helper actually reaches the device.
        Audio.setOutputVolume(0.33);
        for (let i = 0; i < 20; ++i) wait(100);
        const written = AudioDevices.sink(name)?.volume ?? -1;
        Audio.setOutputVolume(original / 100);
        verify(Math.abs(written - 33) <= 2,
            "device volume stayed at " + written + "% after a 33% write");
    }
}
