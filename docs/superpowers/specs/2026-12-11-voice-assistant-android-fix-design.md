# Voice Assistant Android-Style Fix — Design

Date: 2026-12-11
Approved choices (user, 2026-12-11): symptom = "Listening… stuck, nothing happens";
behaviour = auto-send after a pause; language = Russian + English on the `small` model.

## Intent and why

The floating voice assistant (`services/VoiceAssistant.qml` +
`modules/ii/voiceAssistant/VoiceAssistantWindow.qml`, wired in `shell.qml` to
`services/SpeechToText.qml` → `scripts/ai/stt/stt.py` → `Ai.sendUserMessage()`)
was reported as "incorrectly working": activating it shows "Listening…" and
nothing ever comes back.

## Evidence gathered before design (systematic debugging, Phase 1)

- Existing gates pass today: `test_stt_backend` 12 passed,
  `test_voice_assistant_wiring` 18 passed, shell QML `tst_voice_assistant`
  13 passed + `tst_speech_to_text` 16 passed.
- Backend is healthy offline: venv has `faster-whisper 1.2.1`; `base` (139 MB)
  and `tiny` (73 MB) models present; real espeak phrase through both
  `transcribe` and `stream --audio` returned correct JSON in ~3 s, including
  at 0.03x gain.
- Live mic path is the suspect layer: a live `stream` session while a phrase
  played through the laptop speakers produced **0 segments** (the same capture
  via `stream --audio` produced 1 garbled segment). Quiet room signal
  (p50 frame RMS ≈ 0.003) sits near the VAD threshold, the pinned STT source
  is the laptop analog mic while the active output is a Bluetooth headset,
  and `qs ipc call voiceAssistant status` exposes no error/recorder state —
  so the failure is silent and was undiagnosable from the UI.
- By construction (code inspection): streamed phrases are only a preview;
  nothing reaches the AI until the user manually stops, which is not the
  Android-style flow requested. Backend errors only reach the recordings
  history tooltip; the floating window shows no error or "Transcribing…" state.
- `scripts/headset-voice-button.py` ends with stray `EOF` / `chmod +x …`
  heredoc junk lines (syntactically valid, unreachable after the infinite
  `main()` loop, but wrong).

## Goals / non-goals / anti-goals

Goals:
1. Make every failure visible: recorder state, error text, transcribing
   state — in the floating window and over IPC (`voiceAssistant status`,
   new `stt status`).
2. Android-style turn-taking for the assistant only: a committed phrase
   followed by a configurable pause auto-stops the recording; the finished
   transcript is sent to the AI without a second press. Manual toggle,
   bar dictation, and sidebar-chat dictation keep current behaviour.
3. A stale/missing pinned microphone source falls back to the PipeWire
   default source for that session instead of capturing from a dead target.
4. A repeatable diagnostic (`scripts/ai/stt/check-stt.sh`) that verifies
   venv, model, offline transcription (EN + RU fixtures), live segment
   emission, and capture levels, without typing anything into user apps.
5. Russian + English accuracy: use the `small` model (pre-downloaded,
   462 MB) in the live user config; `language: auto` stays.

Non-goals: spoken (TTS) replies (text-only per earlier agreed spec);
persistent Whisper daemon / partial-word streaming; settings UI for the new
keys (no settings UI exists for `voiceAssistant` today); changing dictation
targets (`type`/`clipboard`/`chat`).

Anti-goal: never leave "Listening…" stuck silently — any refused start,
backend error, or empty result must surface in the window and in `status`.

## Constraints

- Never kill/reload Hyprland or Quickshell during verification; sync to the
  deployed copy and let the user reload.
- QML services with logic map to `tests/shell-tests/tst_<name>.qml`; GUI
  window declares no top-level `function`.
- Existing test contracts keep passing (`buildCommand` source behaviour in
  the sandbox where no devices exist must be preserved).

## Approaches considered

A. Probe-only report. Diagnose and document, change no behaviour.
   Rejected: user asked for the fix, and the missing auto-stop is a
   by-construction gap.
B. **Targeted fixes (chosen):** observability + assistant auto-stop +
   source fallback + visible errors + diagnostic script + `small` model.
   Each fix is pinned by a failing-first test (QML shell tests, python
   wiring/backend tests). Small, reversible, no new dependencies.
C. Persistent Whisper daemon with partial streaming. Rejected: large
   architecture change, breaks the tested per-session process contract,
   unnecessary while per-session load is ~3 s and buffered.

## Design (chosen, B)

- `services/VoiceAssistant.qml`: new config-backed `autoStop` (bool,
  default true) and `autoStopPauseMs` (int, default 1200); a `Timer`
  restarted by `appendTranscriptSegment()` while listening, stopped by
  `activate()`/`toggle()`/`closeChat()`/`acceptTranscript()`/
  `syncRecorderState()`; on trigger, if still listening with a non-empty
  live transcript, stop via the same path as manual toggle
  (`state = "idle"` + `dictationStopRequested()`). `status()` additionally
  returns `liveTranscript`, `autoStop`, `autoStopPauseMs`.
- `services/SpeechToText.qml`: pure `resolveSourceTarget(configured,
  availableNames, defaultName)` used by `buildCommand()` (configured →
  unchanged; configured missing from a non-empty device list → default
  name; no devices known → configured, preserving sandbox behaviour);
  `configuredSourceNode()` falls back to the default source node under the
  same conditions so the muted check examines the source actually used;
  new `status()` returning recorder/model/source/error state.
- `shell.qml`: `stt` IPC gains `status()` returning `SpeechToText.status()`.
- `VoiceAssistantWindow.qml`: header shows "Transcribing…" while
  `SpeechToText.transcribing`; an error line under the header binds
  `SpeechToText.error` when non-empty.
- `scripts/ai/stt/stt.py`: stream mode logs a `stream stats` line
  (peak energy, voice frames, segments, final noise floor) to stderr so a
  silent VAD failure is measurable from logs/`check-stt.sh`.
- `scripts/ai/stt/check-stt.sh` (new): PASS/FAIL report for commands,
  venv/model, offline EN/RU `transcribe` + `stream --audio`, and a 3 s
  live capture level report (RMS/peak/clipping) from the configured or
  default source. `--offline` skips the live capture.
- `scripts/headset-voice-button.py`: remove stray trailing junk lines.
- Config: `modules/common/Config.qml` + `defaults/system-config.json`
  gain `voiceAssistant.autoStop` / `autoStopPauseMs`; live user config
  sets `stt.model: "small"` (already downloaded) — user reloads after sync.
- Verification: failing-first tests per fix; gates = python tests
  (stt backend + wiring + config snapshot), shell tests
  (voice-assistant, speech-to-text, ai), QML compile check, then a live
  user sign-off (short EN question, RU sentence, speaking into the device
  they actually use) after the user reloads Quickshell.
