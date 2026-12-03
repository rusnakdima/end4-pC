import QtQuick
import QtTest
import Quickshell
import qs.services

/**
 * Every screen must end up with one of the three supported brightness
 * backends. The old code silently called the global brightnessctl fallback
 * for a screen with no DDC and no sysfs backlight, so the external monitor
 * looked like it had a backend but pressing brightness changed the laptop.
 */
TestCase {
    id: testCase
    name: "BrightnessBackends"
    when: true

    function test_every_screen_gets_a_backend() {
        for (let i = 0; i < 100 && Brightness.monitors.length < Quickshell.screens.length; ++i)
            wait(100);
        if (Quickshell.screens.length === 0) return; // headless test host
        compare(Brightness.monitors.length, Quickshell.screens.length);
        for (const monitor of Brightness.monitors) {
            for (let i = 0; i < 50 && !monitor.ready; ++i)
                wait(100);
            verify(monitor.ready, "screen " + monitor.screen.name + " never became ready");
            verify(monitor.isDdc || monitor.isSoftware || monitor.backlightDevice !== "",
                "screen " + monitor.screen.name + " has no brightness backend");
        }
    }

    function test_software_backend_has_a_valid_level() {
        for (let i = 0; i < 100 && Brightness.monitors.length < Quickshell.screens.length; ++i)
            wait(100);
        for (const monitor of Brightness.monitors) {
            if (!monitor.isSoftware) continue;
            verify(monitor.brightness >= 0 && monitor.brightness <= 1,
                "software brightness outside 0..1 on " + monitor.screen.name);
        }
    }

    function test_software_brightness_never_goes_completely_black() {
        for (let i = 0; i < 100 && Brightness.monitors.length < Quickshell.screens.length; ++i)
            wait(100);
        for (const monitor of Brightness.monitors) {
            if (!monitor.isSoftware) continue;
            for (let i = 0; i < 50 && !monitor.ready; ++i)
                wait(100);
            const original = monitor.brightness;
            monitor.setBrightness(0);
            wait(300);
            // Hardware backlights clamp their zero step to 1%; the software
            // layer must leave the same kind of faintly visible image instead
            // of an opaque black surface. 5% visibility is the floor.
            verify(monitor.softwareDimOpacity > 0 && monitor.softwareDimOpacity <= 0.95 + 0.001,
                "software dim at 0 is " + monitor.softwareDimOpacity);
            monitor.setBrightness(original);
            wait(200);
        }
    }
}
