import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.modules.common

/**
 * Behavioral tests for the voice assistant state service. No microphone,
 * backend process or AI request is involved: the service only owns state and
 * emits requests, which shell.qml wires to the real services at runtime.
 */
TestCase {
    id: testCase
    name: "VoiceAssistant"
    when: true

    SignalSpy {
        id: startSpy
        target: VoiceAssistant
        signalName: "dictationStartRequested"
    }
    SignalSpy {
        id: stopSpy
        target: VoiceAssistant
        signalName: "dictationStopRequested"
    }
    SignalSpy {
        id: requestSpy
        target: VoiceAssistant
        signalName: "assistantRequested"
    }

    function reset() {
        VoiceAssistant.closeChat();
        VoiceAssistant.syncRecorderState(false, false);
        startSpy.clear();
        stopSpy.clear();
        requestSpy.clear();
    }

    function test_enabled_flag_mirrors_config() {
        compare(VoiceAssistant.enabled, Config.options.voiceAssistant.enabled);
    }

    function test_activate_enters_listening_and_requests_dictation_once() {
        reset();
        VoiceAssistant.activate();
        compare(VoiceAssistant.state, "listening");
        compare(startSpy.count, 1);
        VoiceAssistant.activate();
        compare(startSpy.count, 1);
    }

    function test_activate_opens_chat_while_listening() {
        reset();
        VoiceAssistant.activate();
        compare(VoiceAssistant.state, "listening");
        // The chat surface must appear as soon as listening starts.
        compare(VoiceAssistant.chatVisible, true);
        compare(VoiceAssistant.pendingTranscript, "");
    }

    function test_live_transcript_accumulates_and_clears() {
        reset();
        VoiceAssistant.appendTranscriptSegment("hello");
        VoiceAssistant.appendTranscriptSegment("world");
        compare(VoiceAssistant.liveTranscript, "hello world");
        compare(VoiceAssistant.chatVisible, true);
        VoiceAssistant.acceptTranscript("hello world");
        compare(VoiceAssistant.liveTranscript, "");
    }

    function test_close_chat_stops_active_dictation() {
        reset();
        VoiceAssistant.activate();
        VoiceAssistant.closeChat();
        compare(VoiceAssistant.state, "idle");
        compare(VoiceAssistant.chatVisible, false);
        compare(stopSpy.count, 1);
    }

    function test_cancel_listening_keeps_chat_open() {
        reset();
        VoiceAssistant.activate();
        VoiceAssistant.toggle();
        compare(VoiceAssistant.state, "idle");
        compare(stopSpy.count, 1);
        // Cancelling dictation must not close the chat window; only closeChat() does.
        compare(VoiceAssistant.chatVisible, true);
    }

    function test_toggle_stops_when_listening() {
        reset();
        VoiceAssistant.activate();
        VoiceAssistant.toggle();
        compare(VoiceAssistant.state, "idle");
        compare(stopSpy.count, 1);
    }

    function test_accept_transcript_opens_chat_and_emits_trimmed_text() {
        reset();
        VoiceAssistant.acceptTranscript("  what time is it  ");
        compare(VoiceAssistant.state, "chat");
        compare(VoiceAssistant.chatVisible, true);
        compare(VoiceAssistant.pendingTranscript, "what time is it");
        compare(requestSpy.count, 1);
        compare(requestSpy.signalArguments[0][0], "what time is it");
    }

    function test_empty_transcript_is_ignored() {
        reset();
        VoiceAssistant.acceptTranscript("   ");
        compare(requestSpy.count, 0);
        compare(VoiceAssistant.chatVisible, false);
    }

    function test_close_chat_resets_state() {
        reset();
        VoiceAssistant.acceptTranscript("hello");
        VoiceAssistant.closeChat();
        compare(VoiceAssistant.chatVisible, false);
        compare(VoiceAssistant.state, "idle");
        compare(VoiceAssistant.pendingTranscript, "");
    }

    function test_sync_recorder_state_clears_stale_listening() {
        reset();
        VoiceAssistant.activate();
        VoiceAssistant.syncRecorderState(false, false);
        compare(VoiceAssistant.state, "idle");
    }

    function test_status_reports_state() {
        reset();
        VoiceAssistant.activate();
        const status = VoiceAssistant.status();
        compare(status.state, "listening");
        compare(status.chatVisible, true);
        compare(status.enabled, Config.options.voiceAssistant.enabled);
    }

    function test_status_includes_live_transcript_and_auto_stop() {
        reset();
        VoiceAssistant.appendTranscriptSegment("hello");
        const status = VoiceAssistant.status();
        compare(status.liveTranscript, "hello");
        compare(status.autoStop, VoiceAssistant.autoStop);
        compare(status.autoStopPauseMs, VoiceAssistant.autoStopPauseMs);
        compare(status.autoStopPending, VoiceAssistant.autoStopPending);
    }

    function test_auto_stop_not_armed_before_first_segment() {
        reset();
        VoiceAssistant.activate();
        compare(VoiceAssistant.autoStopPending, false);
    }

    function test_auto_stop_fires_after_segment_pause() {
        const blockWrites = Config.blockWrites;
        const savedPause = Config.options.voiceAssistant.autoStopPauseMs;
        const savedAutoStop = Config.options.voiceAssistant.autoStop;
        Config.blockWrites = true;
        try {
            compare(Config.setNestedValue("voiceAssistant.autoStop", true), true);
            compare(Config.setNestedValue("voiceAssistant.autoStopPauseMs", 200), true);
            compare(VoiceAssistant.autoStopPauseMs, 200);
            reset();
            VoiceAssistant.activate();
            VoiceAssistant.appendTranscriptSegment("hello");
            compare(VoiceAssistant.autoStopPending, true);
            wait(2500); // let the pause timer fire (300 ms floor in the service)
            verify(stopSpy.count > 0, "auto-stop never fired after the pause");
            compare(VoiceAssistant.state, "idle");
            compare(stopSpy.count, 1);
        } finally {
            Config.setNestedValue("voiceAssistant.autoStopPauseMs", savedPause);
            Config.setNestedValue("voiceAssistant.autoStop", savedAutoStop);
            Config.blockWrites = blockWrites;
            reset();
        }
    }

    function test_auto_stop_can_be_disabled_in_config() {
        const blockWrites = Config.blockWrites;
        const savedPause = Config.options.voiceAssistant.autoStopPauseMs;
        const savedAutoStop = Config.options.voiceAssistant.autoStop;
        Config.blockWrites = true;
        try {
            compare(Config.setNestedValue("voiceAssistant.autoStop", false), true);
            compare(Config.setNestedValue("voiceAssistant.autoStopPauseMs", 200), true);
            reset();
            VoiceAssistant.activate();
            VoiceAssistant.appendTranscriptSegment("hello");
            compare(VoiceAssistant.autoStopPending, false);
        } finally {
            Config.setNestedValue("voiceAssistant.autoStopPauseMs", savedPause);
            Config.setNestedValue("voiceAssistant.autoStop", savedAutoStop);
            Config.blockWrites = blockWrites;
            reset();
        }
    }
}
