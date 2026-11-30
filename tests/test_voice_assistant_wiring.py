"""Source-level wiring checks for the voice assistant flow.

The QML service owns state; shell.qml owns the side effects (microphone, AI
request, IPC, floating window). These tests pin the connections between them
without starting a compositor or an AI backend.
"""

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SHELL = ROOT / "shell.qml"
STT = ROOT / "services/SpeechToText.qml"


def block(path, needle, span=420):
    text = path.read_text()
    pos = text.find(needle)
    if pos < 0:
        return ""
    return text[pos:pos + span]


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

    def test_shell_stops_dictation_on_stop_request(self):
        handler = block(SHELL, "function onDictationStopRequested")
        self.assertIn("SpeechToText.recording", handler)
        self.assertIn("SpeechToText.stopRecording()", handler)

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


if __name__ == "__main__":
    unittest.main()
