import QtQuick
import QtTest
import qs.services

TestCase {
    name: "BrightnessHardening"

    function test_software_dim_floor_matches_the_hardware_minimum_step() {
        // Hardware backlights clamp their zero step to ~1%; the software
        // layer must leave the same faintly visible image (1% visible owns
        // 99% opacity), not the old brighter 5% floor.
        compare(Brightness.softwareDimOpacityFor(0), 0.99);
        compare(Brightness.softwareDimOpacityFor(1), 0);
        verify(Math.abs(Brightness.softwareDimOpacityFor(0.5) - 0.495) < 0.0001);
        compare(Brightness.softwareDimOpacityFor(2), 0);
        compare(Brightness.softwareDimOpacityFor(-1), 0.99);
    }

    function test_software_state_key_prefers_monitor_identity() {
        compare(Brightness.softwareStateKeyFor({ name: "DP-2", model: "ARZOPA GWD", serialNumber: "ABC123" }),
            "ARZOPA GWD|ABC123");
        // No usable serial: fall back to the connector name (legacy keys).
        compare(Brightness.softwareStateKeyFor({ name: "DP-2", model: "ARZOPA GWD", serialNumber: "0" }), "DP-2");
        compare(Brightness.softwareStateKeyFor({ name: "eDP-1", model: "", serialNumber: "" }), "eDP-1");
    }

    function test_ddc_detect_block_parsing() {
        const valid = "Display 1\n"
            + "  I2C bus:          /dev/i2c-13\n"
            + "  DRM connector:    card1-DP-2\n"
            + "  Monitor:          GWD:ARZOPA:000000000000";
        const parsed = Brightness.parseDdcDetectBlock(valid);
        verify(parsed !== null);
        compare(parsed.name, "DP-2");
        compare(parsed.busNum, "13");

        const invalid = "Invalid display\n"
            + "  I2C bus:          /dev/i2c-2\n"
            + "  DRM connector:    card1-eDP-1";
        compare(Brightness.parseDdcDetectBlock(invalid), null);

        const noBus = "Display 2\n  DRM connector:    card1-HDMI-A-1";
        compare(Brightness.parseDdcDetectBlock(noBus), null);
    }

    function test_internal_panels_never_match_ddc() {
        const saved = Brightness.ddcMonitors;
        Brightness.ddcMonitors = [
            { name: "eDP-1", busNum: "2" },
            { name: "DP-2", busNum: "13" }
        ];
        compare(Brightness.ddcMatchFor("eDP-1", []), null);
        compare(Brightness.ddcMatchFor("DP-2", []).busNum, "13");
        compare(Brightness.ddcMatchFor("DP-2", ["13"]), null);
        Brightness.ddcMonitors = saved;
    }
}
