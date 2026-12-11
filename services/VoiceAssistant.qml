pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell

/**
 * State of the Android-style voice flow.
 *
 * The service deliberately does not touch the microphone, the AI backend or
 * any window: it publishes state and emits requests, which shell.qml wires
 * to SpeechToText, Ai and the floating chat window. That keeps the flow
 * testable without a backend process or an API key.
 */
Singleton {
    id: root

    // idle | listening | chat
    property string state: "idle"
    property bool chatVisible: false
    property string pendingTranscript: ""
    // Phrases streamed while the user is still speaking. They are a live
    // preview in the floating chat, not messages sent to the AI.
    property string liveTranscript: ""

    // Remember the previous state so we can play a sound when listening
    // starts and when it finishes, without firing on every state write.
    property string _prevState: "idle"

    onStateChanged: {
        if (root.state === "listening" && root._prevState !== "listening") {
            Quickshell.execDetached(["paplay", "/usr/share/sounds/freedesktop/stereo/message.oga"]);
        } else if (root._prevState === "listening" && root.state !== "listening") {
            Quickshell.execDetached(["paplay", "/usr/share/sounds/freedesktop/stereo/complete.oga"]);
        }
        root._prevState = root.state;
    }

    readonly property bool enabled: Config.options.voiceAssistant.enabled
    // Android-style turn-taking: after a phrase is streamed, a pause of this
    // length with no new phrase stops the recording and sends the transcript.
    readonly property bool autoStop: Config.options.voiceAssistant.autoStop
    readonly property int autoStopPauseMs: Config.options.voiceAssistant.autoStopPauseMs
    readonly property bool autoStopPending: autoStopTimer.running

    signal dictationStartRequested()
    signal dictationStopRequested()
    signal assistantRequested(string text)

    function activate(): void {
        if (!root.enabled || root.state === "listening") return;
        // Show the chat surface immediately: the user must see the window as
        // soon as listening starts, before any transcript is available.
        autoStopTimer.stop();
        root.pendingTranscript = "";
        root.liveTranscript = "";
        root.chatVisible = true;
        root.state = "listening";
        root.dictationStartRequested();
    }

    function appendTranscriptSegment(text: string): void {
        const phrase = String(text ?? "").trim();
        if (phrase.length === 0) return;
        root.liveTranscript = root.liveTranscript.length > 0
            ? `${root.liveTranscript} ${phrase}`
            : phrase;
        root.chatVisible = true;
        // Each committed phrase restarts the pause countdown: speaking again
        // within the pause keeps the recording (and turn) open.
        if (root.autoStop && root.state === "listening")
            autoStopTimer.restart();
    }

    // Single stop path for the manual toggle, the auto-stop timer and a
    // chat close during a recording.
    function stopListening(): void {
        autoStopTimer.stop();
        if (root.state !== "listening") return;
        root.state = "idle";
        root.dictationStopRequested();
    }

    function toggle(): void {
        if (root.state === "listening") {
            root.stopListening();
            return;
        }
        root.activate();
    }

    function acceptTranscript(text: string): void {
        const trimmed = (text ?? "").trim();
        if (trimmed.length === 0) return;
        autoStopTimer.stop();
        root.pendingTranscript = trimmed;
        root.liveTranscript = "";
        root.chatVisible = true;
        root.state = "chat";
        root.assistantRequested(trimmed);
    }

    function closeChat(): void {
        // Closing the chat during a recording must stop the microphone too;
        // otherwise the bar/pill keeps recording with no visible surface.
        root.stopListening();
        root.chatVisible = false;
        root.pendingTranscript = "";
        root.liveTranscript = "";
        root.state = "idle";
    }

    // The recorder can also be stopped from the bar button; do not leave the
    // pill in "listening" after an external stop.
    function syncRecorderState(recording: bool, transcribing: bool): void {
        if (root.state === "listening" && !recording && !transcribing) {
            autoStopTimer.stop();
            root.state = "idle";
        }
    }

    function status(): var {
        return {
            state: root.state,
            chatVisible: root.chatVisible,
            pendingTranscript: root.pendingTranscript,
            liveTranscript: root.liveTranscript,
            enabled: root.enabled,
            autoStop: root.autoStop,
            autoStopPauseMs: root.autoStopPauseMs,
            autoStopPending: root.autoStopPending
        };
    }

    Timer {
        id: autoStopTimer
        interval: Math.max(300, root.autoStopPauseMs)
        repeat: false
        onTriggered: {
            if (root.state === "listening" && root.liveTranscript.trim().length > 0)
                root.stopListening();
        }
    }
}
