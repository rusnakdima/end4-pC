import QtQuick
import QtTest
import qs.modules.common
import qs.services

/**
 * Pure data-layer checks for the pavucontrol-style audio panel.
 *
 * These run without a sound server: the parser and the option builders are
 * fed a pactl-shaped fixture, so the tests cover what the UI binds to.
 */
TestCase {
    id: testCase
    name: "AudioDevices"
    when: true

    function test_profile_options_keep_available_and_active_entries() {
        const card = {
            name: "alsa_card.test",
            activeProfile: "off",
            profiles: [
                { name: "off", description: "Off", available: true },
                { name: "output:hdmi", description: "HDMI Output", available: false },
                { name: "pro-audio", description: "Pro Audio", available: true }
            ]
        };
        const options = AudioDevices.profileOptions(card);
        compare(options.length, 2);
        verify(options.some(option => option.value === "off"),
            "the active profile must stay selectable");
        verify(options.some(option => option.value === "pro-audio"),
            "available profiles must stay selectable");
        verify(!options.some(option => option.value === "output:hdmi"),
            "an unavailable, inactive profile must not be offered");
    }

    function test_active_but_unavailable_profile_is_labeled() {
        const card = {
            name: "alsa_card.test",
            activeProfile: "output:hdmi",
            profiles: [
                { name: "output:hdmi", description: "HDMI Output", available: false }
            ]
        };
        const options = AudioDevices.profileOptions(card);
        compare(options.length, 1);
        verify(options[0].displayName.includes("unavailable"),
            "the active unavailable profile must explain why it is not usable");
    }

    function test_port_options_keep_available_and_active_entries() {
        const sink = {
            activePort: "analog-output-speaker",
            ports: [
                { name: "analog-output-speaker", description: "Speakers", available: true },
                { name: "analog-output-headphones", description: "Headphones", available: false },
                { name: "hdmi-output-0", description: "HDMI", available: true }
            ]
        };
        const options = AudioDevices.portOptions(sink);
        compare(options.length, 2);
        verify(options.some(option => option.value === "analog-output-speaker"));
        verify(options.some(option => option.value === "hdmi-output-0"));
        verify(!options.some(option => option.value === "analog-output-headphones"));
    }

    function test_cards_key_changes_when_a_port_appears() {
        const card = available => ({
            name: "alsa_card.test",
            description: "Test card",
            activeProfile: "off",
            profiles: [],
            ports: [{ name: "hdmi-output-0", available: available }]
        });
        verify(AudioDevices.cardsKey([card(false)]) !== AudioDevices.cardsKey([card(true)]),
            "card port availability must participate in change detection");
    }

    function test_parse_card_profiles_and_ports() {
        const text = [
            "Card #1",
            "\tName: alsa_card.test",
            "\tProperties:",
            "\t\tdevice.description = \"Test card\"",
            "\tProfiles:",
            "\t\toutput:hdmi: HDMI Output (sinks: 1, sources: 0, priority: 5900, available: no)",
            "\t\tpro-audio: Pro Audio (sinks: 4, sources: 0, priority: 1, available: yes)",
            "\tActive Profile: pro-audio",
            "\tPorts:",
            "\t\thdmi-output-0: HDMI / DisplayPort (type: HDMI, priority: 5900, availability group: Legacy 1, not available)",
            "\tProperties:",
            "\t\tport.type = \"hdmi\""
        ].join("\n");
        const parsed = AudioDevices.parseBlock(text);
        compare(parsed.cards.length, 1);
        compare(parsed.cards[0].description, "Test card");
        compare(parsed.cards[0].activeProfile, "pro-audio");
        compare(parsed.cards[0].profiles.length, 2);
        compare(parsed.cards[0].profiles[0].available, false);
        compare(parsed.cards[0].ports.length, 1);
        compare(parsed.cards[0].ports[0].available, false);
    }

    function test_parse_sink_volume_with_right_padded_percent() {
        const text = [
            "Sink #1",
            "\tName: test_sink",
            "\tVolume: front-left: 16384 /  25% / -36.12 dB,   front-right: 16384 /  25% / -36.12 dB",
            "\tMute: yes",
            "\tFlags: HARDWARE HW_VOLUME_CTRL DECIBEL_VOLUME",
            "\tPorts:",
            "\t\tanalog-output-speaker: Speakers (type: Speaker, priority: 10000, availability group: Legacy 3, availability unknown)",
            "\tActive Port: analog-output-speaker"
        ].join("\n");
        const parsed = AudioDevices.parseBlock(text);
        compare(parsed.sinks.length, 1);
        compare(parsed.sinks[0].volume, 25);
        compare(parsed.sinks[0].mute, true);
        compare(parsed.sinks[0].activePort, "analog-output-speaker");
    }

    // ------------------------------------------------- main output handover
    // When a Bluetooth headset goes away, the main (non-Bluetooth) output is
    // restored as default. The choice is pure so it is testable without audio.

    function test_main_output_prefers_the_remembered_channel() {
        const sinks = [
            { name: "alsa_output.pci.hdmi-stereo" },
            { name: "alsa_output.pci.analog-stereo" },
            { name: "bluez_output.aa_bb.1" }
        ];
        compare(Audio.mainOutputFor(sinks, "alsa_output.pci.analog-stereo"),
            "alsa_output.pci.analog-stereo");
    }

    function test_main_output_skips_a_remembered_device_that_is_gone() {
        const sinks = [
            { name: "alsa_output.pci.hdmi-stereo" },
            { name: "bluez_output.aa_bb.1" }
        ];
        compare(Audio.mainOutputFor(sinks, "alsa_output.pci.analog-stereo"),
            "alsa_output.pci.hdmi-stereo");
    }

    function test_main_output_never_prefers_bluetooth() {
        const sinks = [
            { name: "bluez_output.aa_bb.1" },
            { name: "alsa_output.pci.analog-stereo" }
        ];
        compare(Audio.mainOutputFor(sinks, "bluez_output.aa_bb.1"),
            "alsa_output.pci.analog-stereo");
    }

    function test_main_output_falls_back_to_bluetooth_when_it_is_all_there_is() {
        const sinks = [{ name: "bluez_output.aa_bb.1" }];
        compare(Audio.mainOutputFor(sinks, ""), "bluez_output.aa_bb.1");
    }

    function test_main_output_of_no_outputs_is_empty() {
        compare(Audio.mainOutputFor([], "alsa_output.pci.analog-stereo"), "");
    }

    function test_handover_waits_while_the_bluetooth_output_still_exists() {
        const sinks = [
            { name: "bluez_output.aa_bb.1" },
            { name: "alsa_output.pci.analog-stereo" }
        ];
        compare(Audio.handoverSinkFor("bluez_output.aa_bb.1", sinks,
            "alsa_output.pci.analog-stereo", "bluez_output.aa_bb.1"), "");
    }

    function test_handover_restores_the_main_channel_when_bluetooth_goes_away() {
        const sinks = [
            { name: "alsa_output.pci.hdmi-stereo" },
            { name: "alsa_output.pci.analog-stereo" }
        ];
        // The runtime default is still the vanished headset.
        compare(Audio.handoverSinkFor("bluez_output.aa_bb.1", sinks,
            "alsa_output.pci.analog-stereo", "bluez_output.aa_bb.1"),
            "alsa_output.pci.analog-stereo");
    }

    function test_handover_keeps_the_output_wireplumber_already_fell_back_to() {
        const sinks = [
            { name: "alsa_output.pci.hdmi-stereo" },
            { name: "alsa_output.pci.analog-stereo" }
        ];
        compare(Audio.handoverSinkFor("bluez_output.aa_bb.1", sinks,
            "alsa_output.pci.analog-stereo", "alsa_output.pci.hdmi-stereo"),
            "alsa_output.pci.hdmi-stereo");
    }

    function test_handover_without_a_bluetooth_default_does_nothing() {
        const sinks = [{ name: "alsa_output.pci.analog-stereo" }];
        compare(Audio.handoverSinkFor("", sinks,
            "alsa_output.pci.analog-stereo", "alsa_output.pci.analog-stereo"), "");
    }

    function test_parse_sink_device_api() {
        const text = [
            "Sink #1",
            "\tName: alsa_output.pci-0000_66_00.1.hdmi-stereo",
            "\tProperties:",
            "\t\tdevice.api = \"alsa\"",
            "\t\tfactory.name = \"api.alsa.pcm.sink\""
        ].join("\n");
        const parsed = AudioDevices.parseBlock(text);
        compare(parsed.sinks.length, 1);
        compare(parsed.sinks[0].deviceApi, "alsa",
            "a hardware sink's device.api must be parsed for dynamic classification");
    }

    // ---------------------------------------- auto switch on device connect
    // A hardware output appearing in the sink list is a device with audio
    // output just connected or replugged (Bluetooth headset, monitor HDMI,
    // USB headset) and must become the default output. Virtual sinks must
    // never steal the output.

    function test_appeared_sink_names_reports_only_new_entries() {
        const previous = ["alsa_output.pci.analog-stereo", "alsa_output.pci.hdmi-stereo"];
        const sinks = [
            { name: "alsa_output.pci.analog-stereo" },
            { name: "alsa_output.pci.hdmi-stereo" },
            { name: "bluez_output.41_42_7C_D0_E9_6F.1" }
        ];
        compare(Audio.appearedSinkNames(previous, sinks).join(","),
            "bluez_output.41_42_7C_D0_E9_6F.1");
        compare(Audio.appearedSinkNames(previous,
            [{ name: "alsa_output.pci.analog-stereo" }]).length, 0,
            "a reappearing known sink must not be reported as new");
    }

    function test_auto_switch_picks_a_newly_connected_bluetooth_output() {
        const previous = ["alsa_output.pci.analog-stereo"];
        const sinks = [
            { name: "alsa_output.pci.analog-stereo" },
            { name: "bluez_output.41_42_7C_D0_E9_6F.1" }
        ];
        compare(Audio.autoSwitchSinkFor(previous, sinks),
            "bluez_output.41_42_7C_D0_E9_6F.1");
    }

    function test_auto_switch_picks_a_replugged_external_monitor_output() {
        const previous = [
            "alsa_output.pci-0000_66_00.6.analog-stereo",
            "bluez_output.41_42_7C_D0_E9_6F.1"
        ];
        const sinks = [
            { name: "alsa_output.pci-0000_66_00.6.analog-stereo", deviceApi: "alsa" },
            { name: "bluez_output.41_42_7C_D0_E9_6F.1", deviceApi: "bluez5" },
            { name: "alsa_output.pci-0000_66_00.1.hdmi-stereo", deviceApi: "alsa" }
        ];
        compare(Audio.autoSwitchSinkFor(previous, sinks),
            "alsa_output.pci-0000_66_00.1.hdmi-stereo",
            "replugging a monitor must switch output to its audio sink");
    }

    function test_auto_switch_picks_a_new_usb_audio_output() {
        const previous = ["alsa_output.pci-0000_66_00.6.analog-stereo"];
        const sinks = [
            { name: "alsa_output.pci-0000_66_00.6.analog-stereo", deviceApi: "alsa" },
            { name: "alsa_output.usb-Headset.analog-stereo", deviceApi: "alsa" }
        ];
        compare(Audio.autoSwitchSinkFor(previous, sinks),
            "alsa_output.usb-Headset.analog-stereo");
    }

    function test_auto_switch_ignores_a_hardware_output_that_was_already_known() {
        const sinks = [
            { name: "alsa_output.pci.analog-stereo", deviceApi: "alsa" },
            { name: "bluez_output.41_42_7C_D0_E9_6F.1", deviceApi: "bluez5" }
        ];
        compare(Audio.autoSwitchSinkFor(
            ["alsa_output.pci.analog-stereo", "bluez_output.41_42_7C_D0_E9_6F.1"], sinks), "",
            "an already known output must not trigger another switch");
    }

    function test_auto_switch_ignores_virtual_sinks() {
        const previous = ["alsa_output.pci.analog-stereo"];
        const sinks = [
            { name: "alsa_output.pci.analog-stereo", deviceApi: "alsa" },
            { name: "easyeffects_sink" },
            { name: "auto_null" },
            { name: "ee_soe_output_level" }
        ];
        compare(Audio.autoSwitchSinkFor(previous, sinks), "",
            "virtual/filter sinks must not steal the output");
    }

    function test_auto_switch_ignores_a_disappearing_output() {
        const previous = [
            "alsa_output.pci.analog-stereo",
            "bluez_output.41_42_7C_D0_E9_6F.1"
        ];
        const sinks = [{ name: "alsa_output.pci.analog-stereo", deviceApi: "alsa" }];
        compare(Audio.autoSwitchSinkFor(previous, sinks), "",
            "a removed output must be handled by the handover, not auto-switch");
    }

    function test_auto_switch_picks_the_latest_appeared_hardware_output() {
        const previous = ["alsa_output.pci.analog-stereo"];
        const sinks = [
            { name: "alsa_output.pci.analog-stereo", deviceApi: "alsa" },
            { name: "alsa_output.pci.hdmi-stereo", deviceApi: "alsa" },
            { name: "bluez_output.41_42_7C_D0_E9_6F.1", deviceApi: "bluez5" }
        ];
        compare(Audio.autoSwitchSinkFor(previous, sinks),
            "bluez_output.41_42_7C_D0_E9_6F.1",
            "when several outputs appear in one refresh the newest one wins");
    }
}
