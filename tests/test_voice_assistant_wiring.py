"""Source-level wiring checks for the voice assistant flow.

The QML service owns state; shell.qml owns the side effects (microphone, AI
request, IPC, floating window). These tests pin the connections between them
without starting a compositor or an AI backend.
"""

import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHELL = ROOT / "shell.qml"
STT = ROOT / "services/SpeechToText.qml"
WINDOW = ROOT / "modules/ii/voiceAssistant/VoiceAssistantWindow.qml"
BAR = ROOT / "modules/ii/bar/UtilButtons.qml"
CATALOG = ROOT / "defaults/hyprland/keybinds.json"


def block(path, needle, span=420):
    text = path.read_text()
    pos = text.find(needle)
    if pos < 0:
        return ""
    return text[pos:pos + span]


def around(path, needle, before=220, after=220):
    text = path.read_text()
    pos = text.find(needle)
    if pos < 0:
        return ""
    return text[max(0, pos - before):pos + after]


class VoiceAssistantWiringTest(unittest.TestCase):
    def test_shell_registers_assistant_global_shortcut(self):
        shortcut = block(SHELL, 'name: "voiceAssistantToggle"')
        self.assertIn("CompositorGlobalShortcut", block(SHELL, "CompositorGlobalShortcut {", 2000))
        self.assertIn("VoiceAssistant.toggle()", shortcut)

    def test_shell_exposes_assistant_ipc(self):
        ipc = block(SHELL, 'target: "voiceAssistant"', 900)
        self.assertIn("IpcHandler", block(SHELL, "IpcHandler {", 2400))
        for name in ("toggle", "start", "stop", "close", "status"):
            self.assertIn(f"function {name}()", ipc)
        self.assertIn("VoiceAssistant.status()", ipc)

    def test_shell_starts_dictation_with_assistant_target(self):
        self.assertIn(
            'SpeechToText.toggleDictation("assistant")',
            block(SHELL, "function onDictationStartRequested"),
        )

    def test_shell_shows_streamed_phrases_in_the_chat(self):
        conn = block(SHELL, "target: SpeechToText", 1200)
        self.assertIn("function onTranscriptSegment(text)", conn)
        self.assertIn("VoiceAssistant.appendTranscriptSegment(text)", conn)

    def test_shell_clears_listening_when_start_is_refused(self):
        handler = block(SHELL, "function onDictationStartRequested", 650)
        self.assertIn("SpeechToText.recording", handler)
        self.assertIn("SpeechToText.transcribing", handler)
        self.assertIn("VoiceAssistant.syncRecorderState(false, false)", handler)

    def test_shell_stops_dictation_on_stop_request(self):
        handler = block(SHELL, "function onDictationStopRequested")
        self.assertIn("SpeechToText.recording", handler)
        self.assertIn("SpeechToText.stopRecording()", handler)

    def test_shell_refreshes_local_models_on_voice_activation(self):
        # Local-model discovery runs once at Ai creation; if the local
        # server was still starting at login, refresh on activation so
        # the assistant does not fall back to an online model silently.
        handler = block(SHELL, "function onDictationStartRequested", 800)
        self.assertIn("Ai.refreshLocalModels()", handler)

    def test_shell_sends_assistant_transcript_to_ai(self):
        self.assertIn(
            "Ai.sendUserMessage(text)",
            block(SHELL, "function onAssistantRequested"),
        )

    def test_shell_feeds_recorder_state_and_transcript(self):
        conn = block(SHELL, "target: SpeechToText", 900)
        self.assertIn("VoiceAssistant.syncRecorderState(", conn)
        self.assertIn("VoiceAssistant.acceptTranscript(text)", conn)
        self.assertIn('deliveryMode === "assistant"', conn)

    def test_speech_to_text_skips_assistant_delivery(self):
        deliver = block(STT, "function deliverTranscript", 700)
        self.assertIn('mode === "chat" || mode === "assistant"', deliver)
        self.assertIn("return;", deliver)

    def test_window_is_movable_floating_window(self):
        # Like Advanced Paste: a regular compositor-managed Window, moved
        # by dragging its header (startSystemMove). The Hyprland rule
        # (test_window_has_hyprland_float_pin_rule) keeps it floating and
        # pinned so it stays on top at the configured size.
        text = WINDOW.read_text()
        self.assertIn("Window {", text)
        self.assertIn('Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint', text)
        self.assertIn("root.startSystemMove()", text)
        self.assertIn("VoiceAssistant.closeChat()", text.split("onClosing:")[1][:200])

    def test_window_uses_configured_size_and_fresh_show(self):
        text = WINDOW.read_text()
        self.assertIn("visible: false", text)
        self.assertIn("root.show()", text)
        self.assertIn("width: Config.options.voiceAssistant.windowWidth", text)
        self.assertIn("height: Config.options.voiceAssistant.windowHeight", text)

    def test_window_has_hyprland_float_pin_rule(self):
        rule = 'title = "Voice Assistant" }, float = true, pin = true'
        snippet = (ROOT / "defaults/hyprland/keybinds-snippet.lua").read_text()
        self.assertIn(rule, snippet)
        catalog = json.loads((ROOT / "defaults/hyprland/keybinds.json").read_text())
        self.assertIn(rule, "\n".join(catalog.get("customPreamble", [])))

    def test_window_size_is_locked_to_config(self):
        text = WINDOW.read_text()
        self.assertIn("Config.options.voiceAssistant.windowWidth", text)
        self.assertIn("Config.options.voiceAssistant.windowHeight", text)

    def test_window_reuses_shared_ai_conversation(self):
        text = WINDOW.read_text()
        self.assertIn("ScriptModel", text)
        self.assertIn("Ai.messageIDs", text)
        self.assertIn("AiMessage", text)

    def test_window_input_and_controls(self):
        text = WINDOW.read_text()
        self.assertIn("StyledTextArea", text)
        self.assertIn("Ai.sendUserMessage(", text)
        self.assertIn("VoiceAssistant.toggle()", text)
        self.assertIn("VoiceAssistant.closeChat()", text)

    def test_shell_loads_window_only_when_enabled(self):
        loader = around(SHELL, 'source: "modules/ii/voiceAssistant/VoiceAssistantWindow.qml"')
        self.assertIn("active: Config.options.voiceAssistant.enabled", loader)

    def test_shell_creates_window_fresh_when_chat_opens(self):
        # Like Peek/AdvancedPaste: the Loader is active only while the
        # surface is open, so the Window is created (and shows itself in
        # onCompleted) at activation time instead of being created
        # invisible at startup and never mapping on Wayland.
        loader = around(SHELL, 'source: "modules/ii/voiceAssistant/VoiceAssistantWindow.qml"')
        self.assertIn("VoiceAssistant.chatVisible", loader)

    def test_bar_has_assistant_button_in_both_styles(self):
        text = BAR.read_text()
        self.assertIn("active: Config.options.voiceAssistant.enabled", text)
        self.assertIn('iconText: "auto_awesome"', text)
        self.assertIn('text: "auto_awesome"', text)
        self.assertGreaterEqual(text.count("VoiceAssistant.toggle()"), 2)

    def test_bar_keeps_existing_dictation_button(self):
        self.assertGreaterEqual(BAR.read_text().count("SpeechToText.toggleDictation()"), 2)

    def test_catalog_binds_keyboard_shortcut_to_assistant(self):
        binds = json.loads(CATALOG.read_text())["binds"]
        matches = [
            b for b in binds
            if b.get("dispatch", {}).get("arg", {}).get("value") == "quickshell:voiceAssistantToggle"
        ]
        self.assertEqual(len(matches), 1)
        bind = matches[0]
        self.assertEqual(bind["id"], "bind-33")
        self.assertEqual(bind["combo"], "SUPER + ALT + V")
        # Description/label and the generated code must describe the new
        # keyboard shortcut, not the old Fn+F7 / headset-button binding.
        for field in ("description", "label"):
            self.assertNotIn("headset", bind[field].lower())
        self.assertIn('hl.bind("SUPER + ALT + code:55"', bind["code"])
        self.assertNotIn("code:248", bind["code"])

    def test_window_previews_streamed_phrase(self):
        text = WINDOW.read_text()
        self.assertIn("VoiceAssistant.liveTranscript", text)

    def test_window_header_shows_listening_state(self):
        text = WINDOW.read_text()
        self.assertIn('VoiceAssistant.state === "listening"', text)
        self.assertIn('Translation.tr("Listening...")', text)
        self.assertIn('Translation.tr("Assistant")', text)

    def test_shell_exposes_stt_status_ipc(self):
        ipc = block(SHELL, 'target: "stt"', 900)
        self.assertIn("function status()", ipc)
        self.assertIn("SpeechToText.status()", ipc)

    def test_speech_to_text_reports_status(self):
        self.assertIn("function status()", STT.read_text())

    def test_launch_capture_reaps_orphaned_backends(self):
        text = STT.read_text()
        # Bracket pattern: matches the backend cmdline, not pgrep's own.
        self.assertIn("[a]i/stt/stt.py", text)
        self.assertIn("orphanReapTimer", text)
        # The just-launched backend is excluded by its exact pid (parent
        # and start-time comparisons both race the asynchronous spawn).
        self.assertIn("sttProcess.processId", text)

    def test_window_shows_transcribing_and_error_state(self):
        text = WINDOW.read_text()
        self.assertIn("SpeechToText.transcribing", text)
        self.assertIn('Translation.tr("Transcribing...")', text)
        self.assertIn("SpeechToText.error", text)

    def test_voice_assistant_auto_stop_config(self):
        config_qml = (ROOT / "modules/common/Config.qml").read_text()
        self.assertIn("property bool autoStop", config_qml)
        self.assertIn("property int autoStopPauseMs", config_qml)
        defaults = json.loads(
            (ROOT / "defaults/system-config.json").read_text()
        )["voiceAssistant"]
        self.assertEqual(defaults["autoStop"], True)
        self.assertEqual(defaults["autoStopPauseMs"], 1200)

    def test_check_stt_diagnostic_script_exists(self):
        import os
        script = ROOT / "scripts/ai/stt/check-stt.sh"
        self.assertTrue(script.is_file())
        self.assertTrue(os.access(script, os.X_OK))
        text = script.read_text()
        self.assertIn("stream --audio", text)
        self.assertIn("pw-record", text)
        self.assertIn("transcribe", text)

    def test_headset_script_has_no_heredoc_junk(self):
        text = (ROOT / "scripts/headset-voice-button.py").read_text()
        self.assertNotIn("\nEOF\n", text)
        self.assertNotIn("chmod +x", text)


if __name__ == "__main__":
    unittest.main()
