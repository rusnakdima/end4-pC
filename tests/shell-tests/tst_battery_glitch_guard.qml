import QtQuick
import QtTest
import Quickshell.Services.UPower
import qs.services

TestCase {
    name: "BatteryGlitchGuard"

    // The transient 0%/Unknown reading UPower exposes while refreshing
    // the device (at full charge, on resume) must never be trusted.
    function test_unknown_and_zero_glitch_readings_are_rejected() {
        verify(!Battery.readingIsValid(UPowerDeviceState.Unknown, 0));
        verify(!Battery.readingIsValid(UPowerDeviceState.Unknown, 1));
        verify(!Battery.readingIsValid(UPowerDeviceState.FullyCharged, 0));
        verify(!Battery.readingIsValid(UPowerDeviceState.Discharging, 0));
    }

    function test_genuine_readings_are_trusted() {
        verify(Battery.readingIsValid(UPowerDeviceState.Empty, 0));
        verify(Battery.readingIsValid(UPowerDeviceState.Discharging, 0.02));
        verify(Battery.readingIsValid(UPowerDeviceState.FullyCharged, 1));
        verify(Battery.readingIsValid(UPowerDeviceState.Charging, 0.5));
    }

    function test_discharging_requires_an_explicit_drain_state() {
        verify(Battery.stateIsDischarging(UPowerDeviceState.Discharging));
        verify(Battery.stateIsDischarging(UPowerDeviceState.PendingDischarge));
        verify(Battery.stateIsDischarging(UPowerDeviceState.Empty));
        verify(!Battery.stateIsDischarging(UPowerDeviceState.Charging));
        verify(!Battery.stateIsDischarging(UPowerDeviceState.FullyCharged));
        verify(!Battery.stateIsDischarging(UPowerDeviceState.PendingCharge));
        verify(!Battery.stateIsDischarging(UPowerDeviceState.Unknown));
    }

    function test_full_charge_on_ac_is_plugged_in() {
        verify(Battery.stateIsPluggedIn(UPowerDeviceState.Charging));
        verify(Battery.stateIsPluggedIn(UPowerDeviceState.PendingCharge));
        verify(Battery.stateIsPluggedIn(UPowerDeviceState.FullyCharged));
        verify(!Battery.stateIsPluggedIn(UPowerDeviceState.Discharging));
        verify(!Battery.stateIsPluggedIn(UPowerDeviceState.Unknown));
    }
}
