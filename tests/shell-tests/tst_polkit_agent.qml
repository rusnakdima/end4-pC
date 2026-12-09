import QtQuick
import QtTest
import qs.services

/**
 * Pure policy decisions for the themed polkit agent. No D-Bus request is
 * started here: the policy functions are pure so they can be asserted without
 * a running polkit daemon.
 */
TestCase {
    id: testCase
    name: "PolkitAgent"
    when: true

    function test_default_low_risk_actions_prefer_pin() {
        const list = PolkitService.defaultLowRiskActions;
        verify(PolkitService.isLowRiskAction("org.freedesktop.udisks2.filesystem-mount", list));
        compare(PolkitService.preferredMethod("org.freedesktop.udisks2.filesystem-mount", list), "pin");
    }

    function test_privileged_actions_default_to_password() {
        const list = PolkitService.defaultLowRiskActions;
        verify(!PolkitService.isLowRiskAction("org.freedesktop.policykit.exec", list));
        compare(PolkitService.preferredMethod("org.freedesktop.policykit.exec", list), "password");
    }

    function test_empty_or_null_action_is_password() {
        const list = PolkitService.defaultLowRiskActions;
        compare(PolkitService.preferredMethod("", list), "password");
        compare(PolkitService.preferredMethod(null, list), "password");
        compare(PolkitService.preferredMethod("org.freedesktop.udisks2.filesystem-mount", []), "password");
    }
}
