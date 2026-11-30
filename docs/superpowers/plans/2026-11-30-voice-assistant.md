# Voice Assistant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One Android-style voice flow in `end4-pC`: GUI button or headphone button → "Listening…" → transcript becomes a message in a floating, always-on-top chat window that survives clicks elsewhere.

**Architecture:** A new `services/VoiceAssistant.qml` singleton owns the state machine and emits side-effect requests; `shell.qml` wires those requests to the existing `SpeechToText` and `Ai` services, registers the global shortcut and IPC target, and hosts the floating `Window`. Whisper STT and `Ai.sendUserMessage()` are reused; replies are text-only.

**Tech Stack:** QML/Qt Quick (Quickshell 0.3.2), `Window` with `Qt.WindowStaysOnTopHint`, Hyprland catalog binds, hosted QtTest shell harness, Python wiring tests.

**Spec:** Approach A agreed in conversation: one controller, two triggers, floating persistent chat, text-only replies.

## Global Constraints

- Never kill, shut down, reload Hyprland or Quickshell during verification; the user reloads after sync.
- Keybind catalog in `defaults/hyprland/keybinds.json` is frozen; generated Lua/JSON are outputs. Adding a bind requires regenerating outputs and re-blessing `defaults/hyprland/keybinds.baseline.json` with `validate_keybind_catalog.py --bless` (user approved 2026-11-30).
- New `services/*.qml` with logic must map to `tests/shell-tests/tst_<name>.qml` and be listed in `tests/shell-tests/shell.qml`; no new coverage exemptions.
- New GUI window declares no top-level `function` (keeps `tests/functional-coverage.sh` clean).
- Headphone hook is `code:248` (`KEY_HEADSETHOOK`, no keysym) only if the hardware emits it — verify live with `wev` before relying on it.
- Existing mic button stays dictation; do not change its behavior.
- Pre-existing untracked files (`forge-control-center/`, `tests/shell-tests/state/.keybind-gen-*`) must not be staged or overwritten.

## Review Focus

- `code:248` is accepted by the catalog validator and appears in generated Lua; if `wev` shows a media key instead, the bind uses that combo — Task 5.
- An assistant transcript must never be typed into the focused app or copied to clipboard — Task 2 (`deliverTranscript` early-return) plus Task 1 signal test.
- Chat window has `Qt.WindowStaysOnTopHint`, no click-away backdrop/close, and closes only through its × button — Task 3 wiring test.
- Muted mic / empty transcript / external stop via bar button cannot leave "Listening…" stuck or an empty chat message — Task 1 tests.
- The floating chat's input sends via `Ai.sendUserMessage()` and reuses `Ai.messageIDs`, so the conversation matches the left sidebar — Task 3 wiring test.

---

### Task 1: Config + assistant state service

**Files:**
- Create: `services/VoiceAssistant.qml`
- Create: `tests/shell-tests/tst_voice_assistant.qml`
- Modify: `modules/common/Config.qml` (after the `stt` block, lines 129-139)
- Modify: `tests/shell-tests/shell.qml` (testFiles array)
- Modify: `tests/functional-coverage.sh` (EXPLICIT_MAP)

**Interfaces:**
- Produces: `property string state` (`idle|listening|chat`), `property bool chatVisible`, `property string pendingTranscript`, `readonly property bool enabled`; signals `dictationStartRequested()`, `dictationStopRequested()`, `assistantRequested(string text)`; functions `activate(): void`, `toggle(): void`, `acceptTranscript(string text): void`, `closeChat(): void`, `syncRecorderState(bool recording, bool transcribing): void`, `status(): var` → `{state, chatVisible, pendingTranscript, enabled}`; config `voiceAssistant.enabled: true`, `voiceAssistant.windowWidth: 420`, `voiceAssistant.windowHeight: 520`.

- [ ] **Step 1: Write the failing test**

`tests/shell-tests/tst_voice_assistant.qml` — a `TestCase` with `SignalSpy` covering: `test_enabled_flag_mirrors_config`, `test_activate_enters_listening_and_requests_dictation_once`, `test_toggle_stops_when_listening`, `test_accept_transcript_opens_chat_and_emits_trimmed_text`, `test_empty_transcript_is_ignored`, `test_close_chat_resets_state`, `test_sync_recorder_state_clears_stale_listening`, `test_status_reports_state`. Assert exact values: state strings, trimmed text, `chatVisible` true after accept and false after close, spy counts.

- [ ] **Step 2: Run the test to verify it fails**

Run: `QUICKSHELL_TEST_FILES=tst_voice_assistant.qml ./tests/run-shell-tests.sh`
Expected: failures naming the missing `VoiceAssistant` singleton.

- [ ] **Step 3: Implement the service and config block**

Create `services/VoiceAssistant.qml` with `pragma Singleton`, `pragma ComponentBehavior: Bound`; `activate()` is a no-op unless enabled and not already listening, sets state `listening`, emits `dictationStartRequested()`; `toggle()` stops when listening (state `idle` + `dictationStopRequested()`) otherwise activates; `acceptTranscript()` ignores empty/whitespace text, otherwise trims, sets `pendingTranscript`/`chatVisible`/state `chat`, emits `assistantRequested(text)`; `closeChat()` clears; `syncRecorderState()` clears a stale `listening` state; `status()` returns the documented object. Add the config block and the test/coverage entries.

- [ ] **Step 4: Run tests, QML compile, coverage**

Run: `QUICKSHELL_TEST_FILES=tst_voice_assistant.qml ./tests/run-shell-tests.sh`
Expected: `failed=0`.

Run: `./tests/qml-compile-check.sh services/VoiceAssistant.qml modules/common/Config.qml && ./tests/functional-coverage.sh`
Expected: QML compile PASS; no `UNMAPPED`/`UNLISTED` line mentioning the new files.

- [ ] **Step 5: Commit**

```bash
git add services/VoiceAssistant.qml modules/common/Config.qml tests/shell-tests/tst_voice_assistant.qml tests/shell-tests/shell.qml tests/functional-coverage.sh
git commit -m "feat(voice-assistant): add assistant state service and config"
```

### Task 2: Shell wiring and transcript routing

**Files:**
- Modify: `shell.qml` (near the existing stt shortcut/IPC, lines 162-189)
- Modify: `services/SpeechToText.qml` (`deliverTranscript`, lines 303-312)
- Create: `tests/test_voice_assistant_wiring.py`

**Interfaces:**
- Consumes: all Task 1 signals/functions; `SpeechToText.toggleDictation(target)`, `SpeechToText.stopRecording()`, `Ai.sendUserMessage(message)`.

- [ ] **Step 1: Write the failing test**

`tests/test_voice_assistant_wiring.py` — unittest asserting in `shell.qml`: a `CompositorGlobalShortcut` named `voiceAssistantToggle` calling `VoiceAssistant.toggle()`; an `IpcHandler { target: "voiceAssistant" }` with `toggle/start/stop/close/status`; `assistantRequested` forwarded to `Ai.sendUserMessage`; `dictationStartRequested` → `SpeechToText.toggleDictation("assistant")`; `dictationStopRequested` → `SpeechToText.stopRecording()`; `SpeechToText` signals feed `VoiceAssistant.syncRecorderState` and `acceptTranscript` only when `deliveryMode === "assistant"`. Assert `services/SpeechToText.qml` returns early for both `"chat"` and `"assistant"` modes.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v`
Expected: failures on the missing wiring.

- [ ] **Step 3: Implement the wiring**

Add to `shell.qml`: a `CompositorGlobalShortcut` named `voiceAssistantToggle`; an `IpcHandler` target `voiceAssistant` with `toggle()`, `start()`, `stop()`, `close()`, `status()`; `Connections` forwarding the three VoiceAssistant signals and receiving `SpeechToText.transcriptReady`/recorder state. Add `if (mode === "chat" || mode === "assistant") return;` to `services/SpeechToText.qml:304`.

- [ ] **Step 4: Run tests and QML compile**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v && ./tests/qml-compile-check.sh shell.qml services/SpeechToText.qml`
Expected: wiring tests PASS; QML compile PASS.

- [ ] **Step 5: Commit**

```bash
git add shell.qml services/SpeechToText.qml tests/test_voice_assistant_wiring.py
git commit -m "feat(voice-assistant): wire trigger, IPC and assistant transcript routing"
```

### Task 3: Floating always-on-top chat window

**Files:**
- Create: `modules/ii/voiceAssistant/VoiceAssistantWindow.qml`
- Modify: `shell.qml` (Loader gated by `Config.options.voiceAssistant.enabled`)
- Modify: `tests/test_voice_assistant_wiring.py`

**Interfaces:**
- Consumes: `VoiceAssistant.chatVisible`, `VoiceAssistant.closeChat()`, `VoiceAssistant.toggle()`, `Config.options.voiceAssistant.windowWidth/windowHeight`, `Ai.messageIDs`, `Ai.sendUserMessage()`.

- [ ] **Step 1: Extend the failing test**

Assert in `modules/ii/voiceAssistant/VoiceAssistantWindow.qml`: flags `Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint`, `visible: VoiceAssistant.chatVisible`, no transparent click-away backdrop or close-on-outside-click, a close button calling `VoiceAssistant.closeChat()`, a `ScriptModel`/`AiMessage` list mirroring `modules/ii/sidebarLeft/AiChat.qml:436-450`, and a `StyledTextArea` input whose send button calls `Ai.sendUserMessage()`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v`
Expected: new window assertions FAIL.

- [ ] **Step 3: Implement the window**

Create the frameless `Window` positioned bottom-right of `Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)`, with header (`auto_awesome` icon, "Assistant" label, close button), message `StyledListView`, and input row copied from `AiChat.qml`'s input area with a mic button calling `VoiceAssistant.toggle()`. No top-level functions. Add the gated Loader in `shell.qml`.

- [ ] **Step 4: Run tests, QML compile, coverage**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v && ./tests/qml-compile-check.sh modules/ii/voiceAssistant/VoiceAssistantWindow.qml shell.qml && ./tests/functional-coverage.sh`
Expected: all PASS; no new `UNMAPPED` lines.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/voiceAssistant/VoiceAssistantWindow.qml shell.qml tests/test_voice_assistant_wiring.py
git commit -m "feat(voice-assistant): add floating persistent chat window"
```

### Task 4: GUI activation button

**Files:**
- Modify: `modules/ii/bar/UtilButtons.qml` (both clusters, around lines 179-250)
- Modify: `tests/test_voice_assistant_wiring.py`

- [ ] **Step 1: Extend the failing test**

Assert an `auto_awesome` button calling `VoiceAssistant.toggle()` appears in both button clusters, visibility bound to `Config.options.voiceAssistant.enabled`, and the existing `SpeechToText.toggleDictation()` mic button remains.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v`
Expected: new button assertions FAIL.

- [ ] **Step 3: Add the button**

Add the assistant button next to the mic button in both clusters; do not change the mic button.

- [ ] **Step 4: Run tests and QML compile**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v && ./tests/qml-compile-check.sh modules/ii/bar/UtilButtons.qml`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/bar/UtilButtons.qml tests/test_voice_assistant_wiring.py
git commit -m "feat(voice-assistant): add GUI activation button to the bar"
```

### Task 5: Headphone button keybind

**Files:**
- Modify: `defaults/hyprland/keybinds.json` (new `bind-33`, combo `code:248`, global dispatch `quickshell:voiceAssistantToggle`)
- Modify: `defaults/hyprland/keybinds.baseline.json` via `--bless`
- Modify: generated live Lua/JSON under `~/.config/hypr` and `~/.config/quickshell/end4-pC/state`
- Modify: `tests/test_voice_assistant_wiring.py`

- [ ] **Step 1: Confirm the emitted keycode**

User runs `wev` (or `evtest`) and presses the headphone button; record the keycode. If it is not 248, use the observed `code:<n>` or media keysym.

- [ ] **Step 2: Extend the failing test**

Assert a catalog entry with `combo == "code:248"` and `dispatch.arg.value == "quickshell:voiceAssistantToggle"`; run: `python3 -m unittest tests.test_voice_assistant_wiring -v`; expected FAIL.

- [ ] **Step 3: Add the bind, regenerate, bless**

Add the catalog entry. Regenerate with `scripts/hyprland/generate_keybinds.py --catalog defaults/hyprland/keybinds.json --main-out <live>/hyprland/keybinds.lua --custom-out <live>/custom/keybinds.lua --commands-out <live>/state/generated-commands.json --exec-mode bridge`, then run `python3 scripts/hyprland/validate_keybind_catalog.py --bless`.

- [ ] **Step 4: Validate**

Run: `python3 scripts/hyprland/validate_keybind_catalog.py && python3 -m unittest tests.test_voice_assistant_wiring -v`
Expected: validator exits 0; wiring tests PASS.

- [ ] **Step 5: Commit**

```bash
git add defaults/hyprland/keybinds.json defaults/hyprland/keybinds.baseline.json tests/test_voice_assistant_wiring.py
git commit -m "feat(voice-assistant): bind headset hook key to assistant"
```

### Task 6: Full gates and live acceptance

- [ ] **Step 1: Run full gates**

Run: `./tests/run-python-tests.sh && ./tests/run-qml-tests.sh && ./tests/qml-compile-check.sh && ./tests/functional-coverage.sh && python3 tests/icon-audit.py`
Expected: all at recorded baselines, with only known pre-existing failures named.

- [ ] **Step 2: Live checklist (user reloads themselves)**

Both bar button and headphone button show "Listening…"; a second press stops; the transcript appears as a user bubble in the floating window and streams an AI reply; the window stays on top and stays open after clicking another app; × closes it; the old mic button still dictation-types into the focused app; `qs ipc call voiceAssistant status` reports state.

- [ ] **Step 3: Commit any live-fix deltas**

```bash
git add -u
git commit -m "fix(voice-assistant): live acceptance deltas"
```
