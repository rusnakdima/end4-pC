import QtQuick
import QtTest
import qs.services
import qs.modules.common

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
        Vnc.handleClientState(JSON.stringify({
            connected: true, count: 1, screenHidden: true,
            hideMode: "black", hideOutput: "eDP-1, DP-2",
            hideOutputs: ["eDP-1", "DP-2"]
        }));
        compare(Vnc.hideOutputs.length, 2);
        compare(Vnc.hideOutputs[1], "DP-2");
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
        compare(Vnc.adaptiveActive, false);
        compare(Vnc.adaptivePortrait, false);
    }

    function test_adaptive_portrait_state_and_runtime_layout_override() {
        const originalVertical = Config.options.bar.vertical;
        const originalBottom = Config.options.bar.bottom;
        const originalDockPosition = Config.options.dock.position;

        Vnc.handleClientState(JSON.stringify({
            connected: true,
            count: 1,
            adaptiveActive: true,
            adaptiveTarget: "DP-2",
            adaptiveWidth: 864,
            adaptiveHeight: 1920
        }));
        compare(Vnc.adaptiveActive, true);
        compare(Vnc.adaptiveTarget, "DP-2");
        compare(Vnc.adaptiveWidth, 864);
        compare(Vnc.adaptiveHeight, 1920);
        compare(Vnc.adaptivePortrait, true);
        compare(Config.options.bar.vertical, true);
        compare(Config.options.bar.bottom, false);
        compare(Config.options.dock.position, "left");

        Vnc.handleClientState(JSON.stringify({
            connected: true,
            count: 1,
            adaptiveActive: true,
            adaptiveTarget: "DP-2",
            adaptiveWidth: 1920,
            adaptiveHeight: 864,
            adaptiveFallback: true,
            adaptiveOrientation: "landscape"
        }));
        compare(Vnc.adaptivePortrait, false);
        compare(Config.options.bar.vertical, originalVertical);
        compare(Config.options.bar.bottom, originalBottom);
        compare(Config.options.dock.position, originalDockPosition);
    }
}
