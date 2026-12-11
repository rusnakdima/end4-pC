# Voice Assistant Android-Style Fix Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Fix the stuck "Listening…" voice assistant: visible recorder errors, Android-style auto-send after a pause, stale-mic-source fallback, `small` model for RU+EN, and a repeatable diagnostic.

**Architecture:** `services/VoiceAssistant.qml` owns assistant state and gains an auto-stop timer restarted by each streamed segment; `shell.qml` keeps wiring side effects and gains an `stt status` IPC; `services/SpeechToText.qml` gains pure source resolution + `status()`; the floating window surfaces transcribing/error state; `stt.py` logs stream VAD stats; a new `check-stt.sh` verifies the whole chain.

**Tech Stack:** QML/Qt Quick (Quickshell), Python stdlib + faster-whisper backend, QtTest shell harness, pytest/unittest wiring tests.

**Spec:** `docs/superpowers/specs/2026-12-11-voice-assistant-android-fix-design.md`

## Global Constraints

- Never kill, shut down, or reload Hyprland/Quickshell during verification; sync, then the user reloads.
- No top-level `function` declarations in `VoiceAssistantWindow.qml` (functional-coverage gate).
- Sandbox QML tests have no PipeWire devices: source resolution must keep the configured target when the device list is empty.
- No new pip/system dependencies; `small` model is pre-downloaded into the user HF cache.

## Review Focus

- User speaks a short first phrase immediately after activation (while the model loads): buffered audio must still produce a segment and auto-stop must not fire before it.
- User pauses mid-sentence > pause but < autoStopPauseMs after a segment: recording must continue and append the next phrase.
- Backend dies / mic muted / source missing: window must show the error and IPC status must report it; "Listening…" must not stick.
- Quiet or distant speech near the VAD floor: `stream stats` stderr line must show peak/voice frames so sensitivity is tunable from evidence.
- Dictation (bar button, sidebar chat mic) must be unchanged: no auto-stop, same delivery targets.

---

### Task 1: Observability — status everywhere, window error state

**Files:**
- Modify: `services/VoiceAssistant.qml` (`status()` adds `liveTranscript`, `autoStop`, `autoStopPauseMs` — Task 3 adds the latter two properties)
- Modify: `services/SpeechToText.qml` (add `status(): var`)
- Modify: `shell.qml` (`stt` IpcHandler gains `status()`)
- Modify: `modules/ii/voiceAssistant/VoiceAssistantWindow.qml` (transcribing header + error line)
- Test: `tests/test_voice_assistant_wiring.py`, `tests/shell-tests/tst_speech_to_text.qml`, `tests/shell-tests/tst_voice_assistant.qml`

**Interfaces:**
- Produces: `SpeechToText.status()` → `{enabled,state,recording,transcribing,error,transcript,model,language,device,computeType,source,streaming,elapsedSeconds,deliveryMode}`; IPC `qs -c end4-pC ipc call stt status`; `VoiceAssistant.status()` superset with `liveTranscript`.

- [x] Step 1: Write failing tests (wiring: `stt` IPC `status`, window binds `SpeechToText.error`/`SpeechToText.transcribing`, `SpeechToText.status` present in service; QML: `SpeechToText.status()` defaults and `VoiceAssistant.status().liveTranscript`).
- [x] Step 2: Run: `python3 -m pytest tests/test_voice_assistant_wiring.py -q` and shell tests → FAIL for missing pieces.
- [x] Step 3: Implement the four modifications above.
- [x] Step 4: Run both suites + `./tests/qml-compile-check.sh shell.qml services/SpeechToText.qml services/VoiceAssistant.qml modules/ii/voiceAssistant/VoiceAssistantWindow.qml` → PASS.
- [x] Step 5: Commit `feat(voice): surface recorder status and errors in window and IPC`.

### Task 2: Stale microphone source fallback

**Files:**
- Modify: `services/SpeechToText.qml` (`resolveSourceTarget(configured, availableNames, defaultName)`, `buildCommand()`, `configuredSourceNode()`)
- Test: `tests/shell-tests/tst_speech_to_text.qml`

**Interfaces:**
- Produces: `resolveSourceTarget("", any, any) === ""`; configured found → configured; configured missing + non-empty list → defaultName; configured missing + empty list → configured (sandbox).

- [x] Step 1: Write failing tests for the four `resolveSourceTarget` cases.
- [x] Step 2: Run `QUICKSHELL_TEST_FILES=tst_speech_to_text.qml ./tests/run-shell-tests.sh` → FAIL.
- [x] Step 3: Implement pure helper; `buildCommand` pushes `--source-target` only for a non-empty resolved target; `configuredSourceNode` falls back to `Audio.source` when devices exist but the configured name is absent.
- [x] Step 4: Run shell tests → PASS (existing source-selection test unchanged).
- [x] Step 5: Commit `fix(stt): fall back to default mic when configured source is gone`.

### Task 3: Android-style auto-stop for the assistant

**Files:**
- Modify: `modules/common/Config.qml` (`voiceAssistant.autoStop: true`, `autoStopPauseMs: 1200`)
- Modify: `defaults/system-config.json` (same keys)
- Modify: `services/VoiceAssistant.qml` (timer + `stopListening()`)
- Test: `tests/shell-tests/tst_voice_assistant.qml`, `tests/test_voice_assistant_wiring.py`

**Interfaces:**
- Consumes: `appendTranscriptSegment(text)` (existing), `dictationStopRequested` signal (existing).
- Produces: after a segment while `state === "listening"`, `dictationStopRequested` fires once `autoStopPauseMs` elapses with no new segment; manual toggle/close paths unchanged; no auto-stop before the first segment.

- [x] Step 1: Write failing tests: segment → spy waits → stopped; no segment → still listening; `autoStop` off → still listening after segment.
- [x] Step 2: Run shell tests → FAIL.
- [x] Step 3: Implement timer as specified in the design doc; stop it in `activate/closeChat/acceptTranscript/syncRecorderState(false,false)`.
- [x] Step 4: Run shell tests + wiring + config snapshot tests → PASS.
- [x] Step 5: Commit `feat(voice): auto-stop assistant recording after speech pause`.

### Task 4: Backend stream stats + headset script cleanup

**Files:**
- Modify: `scripts/ai/stt/stt.py` (`stream_audio` tracks peak energy/voice frames, logs `stt: stream stats peak=… voice_frames=… segments=…`)
- Modify: `scripts/headset-voice-button.py` (remove trailing `EOF`/`chmod` junk lines)
- Test: `tests/test_stt_backend.py`, `tests/test_voice_assistant_wiring.py`

- [x] Step 1: Write failing tests: stream of tone fixture logs `stream stats` with `voice_frames>0`; headset script contains no `chmod +x` line.
- [x] Step 2: Run `python3 -m pytest tests/test_stt_backend.py tests/test_voice_assistant_wiring.py -q` → FAIL.
- [x] Step 3: Implement stats tracking/logging; delete junk lines.
- [x] Step 4: Run tests → PASS.
- [x] Step 5: Commit `fix(stt): log stream VAD stats; clean headset script tail`.

### Task 5: Diagnostic script, live config, sync, sign-off

**Files:**
- Create: `scripts/ai/stt/check-stt.sh` (`--offline` skips live capture; PASS/FAIL lines; EN+RU espeak fixtures; 3 s capture RMS/peak report)
- Modify (live only, not repo): `/home/dmitriy/.config/illogical-impulse/config.json` → `stt.model: "small"`, `voiceAssistant.autoStop/autoStopPauseMs`
- Test: `tests/test_voice_assistant_wiring.py` (script exists, executable, references `stream --audio` and `pw-record`)

- [x] Step 1: Write failing wiring test for the script.
- [x] Step 2: Run → FAIL.
- [x] Step 3: Implement script; run it as user `dmitriy` → all offline checks PASS.
- [x] Step 4: Full gates: `tests/run-python-tests.sh`, shell tests (`tst_voice_assistant`, `tst_speech_to_text`, `tst_ai`), `qml-compile-check.sh`, `functional-coverage.sh`.
- [x] Step 5: Sync repo → deployed copy; tell user exact reload + live test phrases (EN short, RU sentence, into the mic they actually use); record IPC `status` during/after.
- [ ] Step 6: Live user sign-off after reload (EN short question, RU sentence, into the mic actually used).
