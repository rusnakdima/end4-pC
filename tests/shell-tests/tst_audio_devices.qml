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
}
