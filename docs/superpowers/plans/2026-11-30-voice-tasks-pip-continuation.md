# Google Tasks, Voice Assistant continuation and PiP move fix — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Finish the in-flight Google Tasks and voice-assistant work brought in by the
force pull, and fix the PiP window not being movable after unlock by overriding the
upstream `pin = true` rule.

**Architecture:** Tracks 1 and 2 are verification/gate passes over already-landed commits
(no new product code expected). Track 3 is one small generator change in
`services/WindowMode.qml`: when a rule disables opacity (the PiP case), also emit
`pin = false` in the generated `shellOverrides/windowMode.lua` so the theme overrides
the upstream `pin = true` PiP rule.

**Tech Stack:** QML/Qt Quick (Quickshell), Python unittest, hosted QML shell harness.

**Spec:** `docs/superpowers/specs/2026-11-30-pip-move-after-unlock-design.md`

## Global Constraints

- Never kill, shut down, reload Hyprland or Quickshell during verification; the user
  reloads after sync.
- New `services/*.qml` logic maps to `tests/shell-tests/tst_<name>.qml` and is listed
  in `tests/shell-tests/shell.qml`; no new coverage exemptions.
- The keybind catalog in `defaults/hyprland/keybinds.json` is frozen; generated
  outputs under `~/.config/hypr` are not part of the repo.
- Pre-existing untracked files (`forge-control-center/`, worktrees) must not be staged.
- Live `~/.config/hypr/hyprland/rules.lua` edit is a verification step only.

## Review Focus

- A PiP window must end up movable (not pinned) after a lock/unlock cycle; the
  upstream `pin = true` rule must be overridden by the theme's generated rule.
- The voice assistant's floating chat window must stay on top and survive clicks
  elsewhere; no empty chat message on empty transcript.
- Google Tasks offline queue must flush on next sync; token file stays mode 0600.
- The PiP override must not regress the opacity override or its initial-title match.
- Functional coverage must report no new `UNMAPPED`/`UNLISTED` lines.

---

### Task 1: Google Tasks verification

**Files:**
- Test: `tests/test_google_tasks_docs.py`, `tests/test_google_tasks_oauth.py`,
  `tests/test_google_tasks_service_pins.py`, `tests/test_google_tasks_sync.py`,
  `tests/shell-tests/tst_google_tasks_service.qml`
- Docs: `docs/google-tasks.md`

**Interfaces:**
- Consumes: fake CLI at `tests/fixtures/google_tasks_fake_cli.py`.
- Produces: green gate run; doc drift fixed if any.

- [ ] **Step 1: Run the Google Tasks Python tests**

Run: `python3 -m unittest tests.test_google_tasks_docs tests.test_google_tasks_oauth tests.test_google_tasks_service_pins tests.test_google_tasks_sync -v`
Expected: all PASS.

- [ ] **Step 2: Run the shell test for the Google Tasks service**

Run: `QUICKSHELL_TEST_FILES=tst_google_tasks_service.qml ./tests/run-shell-tests.sh`
Expected: `failed=0`.

- [ ] **Step 3: Doc/coverage check**

Run: `./tests/functional-coverage.sh && python3 tests/icon-audit.py`
Expected: no new `UNMAPPED`/`UNLISTED` lines attributable to Google Tasks.

- [ ] **Step 4: Commit any doc/coverage deltas**

```bash
git add -u
git commit -m "docs(tasks): sync Google Tasks verification deltas" --allow-empty
```

---

### Task 2: Voice assistant verification

**Files:**
- Test: `tests/test_voice_assistant_wiring.py`, `tests/shell-tests/tst_voice_assistant.qml`
- Plan: `docs/superpowers/plans/2026-11-30-voice-assistant.md`

**Interfaces:**
- Consumes: `services/VoiceAssistant.qml`, `services/SpeechToText.qml`,
  `modules/ii/voiceAssistant/VoiceAssistantWindow.qml`, `modules/ii/bar/UtilButtons.qml`,
  `defaults/hyprland/keybinds.json`.
- Produces: green gate run; plan checkboxes reconciled (done in this session).

- [ ] **Step 1: Run the voice-assistant wiring test**

Run: `python3 -m unittest tests.test_voice_assistant_wiring -v`
Expected: PASS.

- [ ] **Step 2: Run the voice-assistant shell test**

Run: `QUICKSHELL_TEST_FILES=tst_voice_assistant.qml ./tests/run-shell-tests.sh`
Expected: `failed=0`.

- [ ] **Step 3: QML compile and coverage**

Run: `./tests/qml-compile-check.sh services/VoiceAssistant.qml modules/ii/voiceAssistant/VoiceAssistantWindow.qml modules/ii/bar/UtilButtons.qml`
Expected: PASS (pre-existing worktree icon-audit noise excluded).

- [ ] **Step 4: Live acceptance (user, after reload)**

Walk the Task 6 checklist in `docs/superpowers/plans/2026-11-30-voice-assistant.md`:
bar button and headset button show "Listening…"; second press stops; transcript
appears as a user bubble and streams an AI reply; window stays on top; × closes;
old mic button still dictation-types; `qs ipc call voiceAssistant status` reports
state.

- [ ] **Step 5: Commit any live-fix deltas**

```bash
git add -u
git commit -m "fix(voice-assistant): live acceptance deltas" --allow-empty
```

---

### Task 3: PiP move fix (code)

**Files:**
- Modify: `services/WindowMode.qml` (generator, `rulesSource`)
- Modify: `tests/shell-tests/tst_window_mode.qml` (regression assertions)
- Live (verification only): `~/.config/hypr/hyprland/rules.lua` line 68
  (`pin = true` → `pin = false`)

**Interfaces:**
- Consumes: `rule.disableOpacity === true` as the PiP marker.
- Produces: generated output contains `pin = false` for both the title match and
  the initial-title match when opacity is disabled.

- [ ] **Step 1: Confirm the pin is the cause (no code change)**

Focus the PiP window and press `SUPER + P` (Window: Pin toggle). If it becomes
movable, the pin is the cause. Also edit live `rules.lua` line 68
`pin = true` → `pin = false` and reload to confirm the symptom disappears
(user reloads).

- [ ] **Step 2: Edit the generator**

In `services/WindowMode.qml` `rulesSource`, when `disableOpacity` is true push
`pin = false` into `props`, and add `pin = false` to the initial-title rule.

- [ ] **Step 3: Write/extend the failing test**

In `tests/shell-tests/tst_window_mode.qml`, assert `src.indexOf("pin = false") !== -1`
in the title-scoped test and `src.match(/pin = false/g).length === 2` in the
initial-title test.

- [ ] **Step 4: Run the window-mode shell test**

Run: `QUICKSHELL_TEST_FILES=tst_window_mode.qml ./tests/run-shell-tests.sh`
Expected: `failed=0`.

- [ ] **Step 5: QML compile and coverage**

Run: `./tests/qml-compile-check.sh services/WindowMode.qml && ./tests/functional-coverage.sh`
Expected: PASS; no new `UNMAPPED`/`UNLISTED` lines.

- [ ] **Step 6: Commit**

```bash
git add services/WindowMode.qml tests/shell-tests/tst_window_mode.qml
git commit -m "fix(windowMode): unpin PiP windows so they stay movable after unlock"
```

---

### Task 4: Full gates

**Files:** none new.

- [ ] **Step 1: Run the full Python suite**

Run: `./tests/run-python-tests.sh`
Expected: all PASS (pre-existing failures named only).

- [ ] **Step 2: Run the full QML suite**

Run: `./tests/run-qml-tests.sh`
Expected: all at recorded baselines.

- [ ] **Step 3: Final commit (if any deltas)**

```bash
git add -u
git commit -m "chore: verification deltas for tasks/voice/PiP continuation" --allow-empty
```
