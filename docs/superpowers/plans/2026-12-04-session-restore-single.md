# Session Restore / QML Gate / Lock Screen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Unblock `install.sh` by fixing the QML compile gate, replace named Hyprland sessions with one macOS-style session controlled by a checkbox in the ii Session screen, remove the session-restore bar controls, and remove the switch-user button from the lock screen's right toolbar.

**Architecture:** `hypr-persist`'s single `last` session is the only session. `restore_on_start` in `~/.config/hypr/hypr-persist.toml` is the checkbox's source of truth; exit actions call one helper command that writes the flag and (when enabled) saves before `closeAllWindows()`. The QML gate is repaired at its two actual defects rather than bypassed. The left lock-screen user pill keeps its dropdown; only the right-toolbar duplicate button goes away.

**Tech Stack:** Bash, Python 3 stdlib, `qmllint` (`/usr/lib/qt6/bin/qmllint`), Quickshell QML, `hypr-persist` 0.1.2.

**Spec:** approved design in conversation; no separate design file was written.

## Global Constraints
- No new dependencies; no changes to `sync.sh --check` (it already runs the gate).
- `hypr-persist` 0.1.2 has no `pin` or `disabled` marker — use `restore_on_start` only.
- The daemon skips its final save when zero windows are tracked; never invert the order *save → closeAllWindows → exit*.
- Only the ii Session screen and ii lock screen change; Waffle's session screen is untouched apart from deleting its bar button.
- No named sessions in UI. IPC `save`/`restore` name arguments stay for compatibility; unnamed means `last`.
- All new user-visible strings use `Translation.tr("…")`; add English keys to `translations/en_US.json`.

## Review Focus
- A user-edited TOML with extra keys (`settle_delay`, `max_preexisting_windows`, `notify`) must survive flag writes → Task 2 `test_set_restore_preserves_other_config_keys_and_is_idempotent`.
- An enabled exit must save while windows still exist → Task 2 `test_prepare_exit_on_saves_unnamed_session_and_sets_flag` plus Task 3 source assertion that `closeAllWindows()` sits inside the `prepareExit` callback.
- A disabled exit must write `false` and never call the binary → Task 2 `test_prepare_exit_off_does_not_call_binary_and_sets_false`.
- A missing `hypr-persist` must never block shutdown → Task 2 `test_prepare_exit_on_with_missing_binary_still_succeeds_with_saved_false` plus Task 3 assertion that the callback runs even when `d.ok` is false.
- After suspend/wake the dropdown must still be reachable from the left pill while the right button is gone → Task 5 layout test.

---

### Task 1: Repair the QML compile gate

**Files:** Modify `tests/gen-qs-modules.sh:48-52`, `tests/qml-compile-check.sh:89-91`, `tests/test_qml_compile_check.sh`; Create `tests/test-gen-qs-modules.sh`.

- [ ] **Step 1: Write failing tests.** In `tests/test-gen-qs-modules.sh`: generate stubs with `./tests/gen-qs-modules.sh "$tmp"`; assert every non-`module` line in every generated `qmldir` matches `^(singleton )?[A-Za-z0-9_]+ 1\.0 .+\.qml$`; assert `/usr/lib/qt6/bin/qmllint -I "$tmp" -I /usr/lib/qt6/qml` on a fixture with `import qs.modules.common.widgets; Item { StyledText {} }` emits no `was not found`. In `tests/test_qml_compile_check.sh`: add a fixture importing `Quickshell.Hyprland` and using `HyprlandFocusGrab {}`, asserting the gate accepts it.
- [ ] **Step 2:** Run `bash tests/test-gen-qs-modules.sh && bash tests/test_qml_compile_check.sh`; expect FAIL on version format and on `HyprlandFocusGrab was not found`.
- [ ] **Step 3:** In `gen-qs-modules.sh`, emit `singleton $base 1.0 $base.qml` and `$base 1.0 $base.qml`. In `qml-compile-check.sh`, build `quickshell_types` from both `name: "X"` and `exports: ["module/X 0.0"]` forms in all `.qmltypes` under `/usr/lib/qt6/qml/Quickshell`.
- [ ] **Step 4:** Re-run both tests; expect PASS.
- [ ] **Step 5:** Run `./tests/qml-compile-check.sh`; expect `PASS: the QML compiles` (previously 4594 diagnostics).
- [ ] **Step 6:** Commit `fix(qml-check): give generated qmldir entries versions and read Quickshell export names`.

### Task 2: Extend `sessionctl.sh` to one session + restore flag

**Files:** Modify `scripts/hypr-session-restore/sessionctl.sh`, `tests/test_session_restore_helper.py`.

**Interfaces:** `HYPERSIST_CONFIG` overrides `${HOME:-/tmp}/.config/hypr/hypr-persist.toml`. `status` adds `restoreOnStart: bool`. New `set-restore on|off` → `{ok:true, action:"set-restore", restoreOnStart:bool}`. New `prepare-exit on|off` → `{ok:true, action:"prepare-exit", restoreOnStart:bool, saved:bool, error?:string}`, exit 0 even when save fails. `save`/`restore` without a name continue to mean `last`.

- [ ] **Step 1:** Add to `SessionCtlTests`: `test_status_reports_restore_on_start_true_and_false`, `test_set_restore_preserves_other_config_keys_and_is_idempotent` (seed a TOML with `settle_delay = 10`, `notify = true`, assert they survive and a second call changes nothing), `test_prepare_exit_on_saves_unnamed_session_and_sets_flag` (fake binary log must be exactly `"save\n"`), `test_prepare_exit_off_does_not_call_binary_and_sets_false`, `test_prepare_exit_on_with_missing_binary_still_succeeds_with_saved_false`.
- [ ] **Step 2:** Run `python3 -m unittest tests.test_session_restore_helper -v`; expect FAIL on the new commands/fields.
- [ ] **Step 3:** Implement the flag read/write with a `python3 - "$CONFIG" "$value" <<'PY'` heredoc that edits only the `restore_on_start` line inside `[general]`, inserting it after `[general]` if absent. Implement `prepare-exit` as `set-restore` then (only when `on` and the binary exists) `"$BIN" save`; never fail the command for a save error.
- [ ] **Step 4:** Re-run the unittest module; expect PASS.
- [ ] **Step 5:** Commit `feat(session-restore): expose restore flag and single-session exit prepare in sessionctl`.

### Task 3: Wire the checkbox and save-before-exit flow

**Files:** Modify `services/SessionRestore.qml`, `modules/common/functions/Session.qml`, `modules/ii/sessionScreen/SessionScreen.qml`, `tests/test_session_restore_wiring.py`.

**Interfaces:** `SessionRestore.restoreOnStart: bool`; `setRestoreOnStart(value: bool): void`; `prepareExit(enabled: bool, callback: function): void` (callback runs after the action finishes, success or failure). `Session.lock/suspend/hibernate/logout/poweroff/reboot/rebootToFirmware/launchTaskManager` signatures unchanged.

- [ ] **Step 1:** Add wiring assertions: service contains `property bool restoreOnStart`, `function setRestoreOnStart`, `function prepareExit`, and still `target: "sessionRestore"`; `Session.qml` contains `SessionRestore.prepareExit(SessionRestore.restoreOnStart,` and every `closeAllWindows()` appears after that call; ii `SessionScreen.qml` contains `check_box`, `check_box_outline_blank`, `Translation.tr("Reopen windows at next login")`, and `SessionRestore.setRestoreOnStart(!SessionRestore.restoreOnStart)`.
- [ ] **Step 2:** Run `python3 -m unittest tests.test_session_restore_wiring -v`; expect FAIL.
- [ ] **Step 3:** In `SessionRestore.qml`: parse `d.restoreOnStart` in `statusProc`; `setRestoreOnStart` calls `runAction(["set-restore", value ? "on" : "off"], "set-restore")`; `prepareExit` stores the callback, runs `["prepare-exit", enabled ? "on" : "off"]`, and in `actionProc.onStreamFinished` invokes the stored callback after `refresh()` regardless of `d.ok`; add IPC `restoreOnStart()` and `setRestoreOnStart(value: bool)`.
- [ ] **Step 4:** In `Session.qml`, add a private `function prepareExit(callback)` that calls `SessionRestore.prepareExit(SessionRestore.restoreOnStart, callback)` on Hyprland and `callback()` otherwise. Wrap the existing bodies of `logout`, `poweroff`, `reboot`, `rebootToFirmware` in `prepareExit(() => { … })` so `closeAllWindows()` stays inside the callback.
- [ ] **Step 5:** In ii `SessionScreen.qml`, add a `RippleButton` below the action grid: `enabled: SessionRestore.available && !SessionRestore.busy`, `contentItem` row with a `MaterialSymbol` whose `text` is `SessionRestore.restoreOnStart ? "check_box" : "check_box_outline_blank"` and a `StyledText` label, `onClicked: SessionRestore.setRestoreOnStart(!SessionRestore.restoreOnStart)`. No two-way `checked` binding.
- [ ] **Step 6:** Run `python3 -m unittest tests.test_session_restore_wiring -v` and `./tests/qml-compile-check.sh`; expect PASS.
- [ ] **Step 7:** Commit `feat(session): one restore checkbox drives save-before-exit`.

### Task 4: Remove the session-restore bar controls and dead config option

**Files:** Delete `modules/ii/bar/SessionRestoreButton.qml`, `modules/ii/bar/SessionRestoreMenu.qml`, `modules/waffle/bar/SessionRestoreButton.qml`, `tests/shell-tests/tst_session_restore_button.qml`; Modify `modules/ii/bar/UtilButtons.qml`, `modules/waffle/bar/WaffleBarContent.qml`, `modules/common/Config.qml`, `modules/ii/settings/pages/ToolsConfig.qml`, `services/SettingsQuickControls.qml`, `tests/shell-tests/shell.qml`, `tests/test_session_restore_wiring.py`; Regenerate `defaults/system-config.json` and `services/SettingsOptionCatalogData.qml`.

- [ ] **Step 1:** Rewrite `test_session_restore_wiring.py`: assert no `SessionRestoreButton`/`SessionRestoreMenu` references, no `showSessionRestore` in Config/defaults/settings files or shell harness list, and still `SessionRestore.refresh()` in `shell.qml` plus the IPC target in the service.
- [ ] **Step 2:** Run that unittest module; expect FAIL.
- [ ] **Step 3:** Delete the four files, remove their loaders/toggles/catalog entries and the `tst_session_restore_button.qml` entry from `tests/shell-tests/shell.qml`. Keep `SessionRestore.qml` and the `shell.qml` refresh.
- [ ] **Step 4:** Run `python3 scripts/generate-system-config.py` and `python3 scripts/generate-settings-option-catalog.py`; expect the removed option gone from both generated files.
- [ ] **Step 5:** Re-run the wiring unittest and `./tests/qml-compile-check.sh`; expect PASS.
- [ ] **Step 6:** Commit `refactor(session): drop named-session bar UI and its config option`.

### Task 5: Remove the lock screen's right switch-user button

**Files:** Modify `modules/ii/lock/LockSurface.qml:548-553`; Create `tests/test-lock-user-switch-layout.sh`; Modify `docs/testing-fast-user-switching.md`.

- [ ] **Step 1:** Write the test: `grep` asserts `LockSurface.qml` has `UserList {` and `userList.togglePopup()` reachable from the pill, has no `id: switchUserButton`, and still references `showSwitchUser`; `Config.qml` and `DockLockConfig.qml` still define/toggle `showSwitchUser`.
- [ ] **Step 2:** Run `bash tests/test-lock-user-switch-layout.sh`; expect FAIL on the `switchUserButton` grep.
- [ ] **Step 3:** Delete only the `IconToolbarButton { id: switchUserButton … }` block from the right toolbar. Leave `UserList` in the left toolbar, the `ActionEnum.SwitchUser` handling, and the config option alone.
- [ ] **Step 4:** Re-run the layout test and `./tests/qml-compile-check.sh`; expect PASS. Update the doc lines that describe the right-toolbar button.
- [ ] **Step 5:** Commit `fix(lock): remove duplicate switch-user button from right toolbar`.

### Task 6: Docs, strings, final verification

**Files:** Modify `docs/session-restore.md`, `README.md`, `translations/en_US.json`.

- [ ] **Step 1:** Rewrite the session-restore docs: single `last` session, ii checkbox → `restore_on_start`, save-before-exit for Shutdown/Reboot/Logout/Firmware, empty next login when unchecked, no bar button, IPC names retained for compatibility. Note `sync.sh --check` is unchanged.
- [ ] **Step 2:** Add `"Reopen windows at next login"` (and any other new literal) to `translations/en_US.json`; keep old keys harmlessly.
- [ ] **Step 3:** Verify all offline checks in one run: `python3 -m unittest discover -s tests -p 'test_*.py'`, `bash tests/test_qml_compile_check.sh`, `bash tests/test-gen-qs-modules.sh`, `bash tests/test-lock-user-switch-layout.sh`, `./tests/qml-compile-check.sh`. Expect no failures and `PASS: the QML compiles`.
- [ ] **Step 4:** Commit `docs(session): document single-session restore and lock toolbar change`.
- [ ] **Step 5:** On the target machine, rerun `./install.sh --reload-sddm`; expect it to pass "Checking QML config" and deploy without `--skip-checks`.
