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

    signal dictationStartRequested()
    signal dictationStopRequested()
    signal assistantRequested(string text)

    function activate(): void {
        if (!root.enabled || root.state === "listening") return;
        // Show the chat surface immediately: the user must see the window as
        // soon as listening starts, before any transcript is available.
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
    }

    function toggle(): void {
        if (root.state === "listening") {
            root.state = "idle";
            root.dictationStopRequested();
            return;
        }
        root.activate();
    }

    function acceptTranscript(text: string): void {
        const trimmed = (text ?? "").trim();
        if (trimmed.length === 0) return;
        root.pendingTranscript = trimmed;
        root.liveTranscript = "";
        root.chatVisible = true;
        root.state = "chat";
        root.assistantRequested(trimmed);
    }

    function closeChat(): void {
        // Closing the chat during a recording must stop the microphone too;
        // otherwise the bar/pill keeps recording with no visible surface.
        if (root.state === "listening")
            root.dictationStopRequested();
        root.chatVisible = false;
        root.pendingTranscript = "";
        root.liveTranscript = "";
        root.state = "idle";
    }

    // The recorder can also be stopped from the bar button; do not leave the
    // pill in "listening" after an external stop.
    function syncRecorderState(recording: bool, transcribing: bool): void {
        if (root.state === "listening" && !recording && !transcribing)
            root.state = "idle";
    }

    function status(): var {
        return {
            state: root.state,
            chatVisible: root.chatVisible,
            pendingTranscript: root.pendingTranscript,
            enabled: root.enabled
        };
    }
}
