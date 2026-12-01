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
}
