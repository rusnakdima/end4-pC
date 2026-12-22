import QtQuick
import QtTest
import Quickshell
import qs.services

/**
 * The pactl mirror must follow default-device changes made outside the shell
 * (WirePlumber switching to a Bluetooth headset, pavucontrol, wpctl).
 *
 * Regression: pactl subscribe reports those as "Event 'change' on server #"
 * and as sink add/remove events, while the subscribe handler only refreshed
 * defaults on "settings" events. AudioDevices.defaultSinkName went stale, so
 * the mixer listed one device as default while PipeWire already played on
 * another, and volume writes (Audio.deviceName) went to the stale device.
 */
TestCase {
    id: testCase
    name: "AudioDefaultsSync"
    when: true

    function waitFor(predicate, timeoutMs) {
        const deadline = Date.now() + (timeoutMs ?? 4000);
        while (Date.now() < deadline) {
            if (predicate()) return true;
            wait(100);
        }
        return predicate();
    }

    function test_external_default_switch_is_observed() {
        for (let i = 0; i < 40 && !AudioDevices.ready; ++i) wait(100);
        if (!AudioDevices.ready || AudioDevices.sinks.length < 2) return;

        const original = AudioDevices.defaultSinkName;
        const other = AudioDevices.sinks.map(sink => sink.name).find(name => name !== original);
        if (!original || !other) return;

        // Driven through pactl, not AudioDevices.setDefaultSink: the setter
        // requests its own refresh and would mask the missing event wiring.
        try {
            Quickshell.execDetached(["pactl", "set-default-sink", other]);
            const observed = waitFor(() => AudioDevices.defaultSinkName === other);
            verify(observed, "default stayed '" + AudioDevices.defaultSinkName
                + "' after pactl switched it to '" + other + "'");
        } finally {
            Quickshell.execDetached(["pactl", "set-default-sink", original]);
            waitFor(() => AudioDevices.defaultSinkName === original);
        }
    }
}
