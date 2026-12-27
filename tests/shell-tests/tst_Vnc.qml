import QtQuick
import QtTest
import qs.services

/**
 * The VNC page and the client-state watcher consume the privacy fields
 * published by end4pc-vnc (screenHidden / hideMode / hideOutput).
 */
TestCase {
    id: testCase
    name: "VncPrivacyState"
    when: true

    function test_client_state_parses_privacy_fields() {
        Vnc.handleClientState(JSON.stringify({
            connected: true,
            count: 1,
            screenHidden: true,
            hideMode: "black",
            hideOutput: "eDP-1"
        }));
        compare(Vnc.clientConnected, true);
        compare(Vnc.clientCount, 1);
        compare(Vnc.screenHidden, true);
        compare(Vnc.hideMode, "black");
        compare(Vnc.hideOutput, "eDP-1");
    }

    function test_client_state_resets_privacy_fields_when_disconnected() {
        Vnc.handleClientState(JSON.stringify({
            connected: false,
            count: 0,
            screenHidden: false,
            hideMode: "",
            hideOutput: ""
        }));
        compare(Vnc.clientConnected, false);
        compare(Vnc.screenHidden, false);
        compare(Vnc.hideMode, "");
        compare(Vnc.hideOutput, "");
    }

    function test_malformed_state_clears_privacy_fields() {
        Vnc.handleClientState(JSON.stringify({
            connected: true, count: 1, screenHidden: true, hideMode: "lock", hideOutput: ""
        }));
        compare(Vnc.screenHidden, true);
        Vnc.handleClientState("not json");
        compare(Vnc.clientConnected, false);
        compare(Vnc.screenHidden, false);
        compare(Vnc.hideMode, "");
        compare(Vnc.hideOutput, "");
    }
}
