# FIDO2 PIN sign-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a separate, hardware-backed FIDO2 PIN sign-in to end4-pC's lock screen, then to themed polkit prompts.

**Architecture:** A third `PamContext` in `LockContext.qml` uses a repo-local `pam/pin.conf` so the typed PIN is verified by `pam_u2f` against the security key; the theme only transports the text. Phase B adds a Quickshell `PolkitAgent` singleton and a themed dialog using `AuthFlow`'s multi-turn conversation.

**Tech Stack:** QML / Quickshell 0.3.1, PAM (`pam_u2f`, `libfido2`), bash, `pamu2fcfg`.

**Spec:** `docs/superpowers/specs/2026-12-09-fido2-pin-signin-design.md`

## Global Constraints

- Never store, log, or forward typed PIN/password text; hand it straight to PAM/polkit.
- FIDO2 PIN must never be passed to `scripts/keyring/unlock.sh`.
- Config key: `lock.security.pin.enabled`, default `false`.
- Authfile path: `/etc/fido2/u2f_keys`, root-owned, mode `0600`.
- Do not stage the user's pre-existing uncommitted changes; stage only files from this plan.
- Final commit and push must run as dmitriy: `sudo -u dmitriy env HOME=/home/dmitriy git ...`.

## Review Focus

- FIDO2 PIN accidentally used for keyring unlock → keyring called only for `authMethod === Password` (Task 3).
- Wrong PIN leaves no fallback → PAM failure clears state and returns to password (Task 3).
- Missing security key at unlock → `pam_u2f` failure falls back to password (Task 3).
- Multi-turn PAM conversation stalls → spike verifies PIN prompt + touch cue (Task 1).
- Two polkit agents registered → provisioning disables system agent before enabling ours (Task 7).

---

### Task 1: Spike — PamContext multi-turn conversation

**Files:** throwaway only (`/tmp/...`), nothing committed.

- [ ] **Step 1:** Write a minimal Quickshell QML using `PamContext` with a temporary PAM file containing `pam_u2f.so ... pinverification=1 cue` and log every `pamMessage` / `responseRequired` / `completed` result.
- [ ] **Step 2:** Run it with the key inserted, enter PIN and touch when prompted; record the conversation sequence.
- [ ] **Step 3:** Run again with a wrong PIN; record failure behaviour.
- [ ] **Step 4:** Write the observed sequence into the spec's Verification section. If `PamContext` cannot complete the conversation, stop and re-plan Task 3 around a helper process before continuing.

### Task 2: PAM config, config defaults and enrollment script

**Files:**
- Create: `modules/common/panels/lock/pam/pin.conf`
- Create: `scripts/fido2/enroll.sh`
- Test: `tests/test-fido2-enroll.sh`
- Modify: `modules/common/Config.qml`, `defaults/system-config.json`

**Interfaces:**
- Produces: `lock.security.pin.enabled` config key; `/etc/fido2/u2f_keys` authfile.

- [ ] **Step 1:** Write `tests/test-fido2-enroll.sh` asserting `--check` is idempotent and that the script refuses to run when no key with a PIN is detected (mock `fido2-token`/`pamu2fcfg` on PATH).
- [ ] **Step 2:** Run it; expected FAIL (script missing).
- [ ] **Step 3:** Create `pin.conf` with `auth sufficient pam_u2f.so authfile=/etc/fido2/u2f_keys cue pinverification=1 userverification=0`.
- [ ] **Step 4:** Create `scripts/fido2/enroll.sh` with `--check`, key/PIN detection, `pamu2fcfg --pin-verification`, root-owned `0600` authfile and config flip.
- [ ] **Step 5:** Add `pin.enabled` under `lock.security` in `Config.qml` and `false` in `defaults/system-config.json`.
- [ ] **Step 6:** Run the test; expected PASS.
- [ ] **Step 7:** Commit only these files.

### Task 3: LockContext PIN method and keyring guard

**Files:**
- Modify: `modules/common/panels/lock/LockContext.qml`, `modules/common/panels/lock/LockScreen.qml`
- Test: `tests/shell-tests/tst_lock_pin.qml`, `tests/test-lock-guard-contract.sh`

**Interfaces:**
- Produces: `authMethod` (`Password|Pin`), `pinText`, `tryPinUnlock()`, `unlocked(authMethod)`.

- [ ] **Step 1:** Write `tst_lock_pin.qml` asserting `tryPinUnlock()` sets `authMethod=Pin`, calls `pinPam.start()`, and that a PAM failure clears `pinText` and emits failure.
- [ ] **Step 2:** Write `tests/test-lock-guard-contract.sh` asserting `unlockKeyring()` is inside an `authMethod === Password` guard.
- [ ] **Step 3:** Run both; expected FAIL.
- [ ] **Step 4:** Implement `pinPam`, `pinText`, `authMethod`, `tryPinUnlock()` in `LockContext.qml`; `onPamMessage` replies to PIN prompts, ignores cue-only messages, clears `pinText` after use.
- [ ] **Step 5:** Guard `unlockKeyring()` in `LockScreen.qml` on `authMethod === Password`.
- [ ] **Step 6:** Run both tests and the QML compile check; expected PASS.
- [ ] **Step 7:** Commit only these files.

### Task 4: Lock-screen method selector UI

**Files:**
- Modify: `modules/waffle/lock/WaffleLock.qml`, `modules/ii/lock/LockSurface.qml`
- Test: QML compile check

- [ ] **Step 1:** Add a Password/PIN selector above the input in `WaffleLock.qml`; PIN mode uses numeric input and "PIN" placeholder; Enter calls `tryPinUnlock()`.
- [ ] **Step 2:** Mirror the selector in `LockSurface.qml` using its existing `ToolbarTextField` and `Appearance` tokens.
- [ ] **Step 3:** Gate the selector on `Config.options.lock.security.pin.enabled` and `fingerprintsConfigured` where relevant.
- [ ] **Step 4:** Run the QML compile check; expected PASS.
- [ ] **Step 5:** Commit only these files.

### Task 5: Settings entry and documentation

**Files:**
- Modify: `services/SettingsOptionCatalogData.qml`, `services/SettingsQuickControls.qml`, `modules/ii/settings/pages/DockLockConfig.qml`, `README.md`

- [ ] **Step 1:** Add the "Sign in with PIN" switch to Dock & Lock → Security, bound to `lock.security.pin.enabled`.
- [ ] **Step 2:** Document enrollment, usage and fallback in `README.md`.
- [ ] **Step 3:** Run the settings catalog test and QML compile check; expected PASS.
- [ ] **Step 4:** Commit only these files.

### Task 6: Phase B — PIN mode in the existing polkit agent (re-scoped)

**Ruling:** the repo already has `services/PolkitService.qml` (registered
polkit agent) plus II/Waffle dialogs. A second `PolkitAgent` would
double-register on D-Bus, so this task extends the existing service/dialogs
instead of creating new ones.

**Files:**
- Modify: `services/PolkitService.qml`, `modules/ii/polkit/PolkitContent.qml`, `modules/waffle/polkit/WPolkitContent.qml`, `modules/common/Config.qml`
- Test: `tests/shell-tests/tst_polkit_agent.qml`, `tests/test-polkit-pin-ui-contract.sh`

**Interfaces:**
- Consumes: Task 3's `authMethod` semantics and the same `pam_u2f` authfile.
- Produces: `polkit.pinForLowRisk` config key.

- [x] **Step 1:** Write `tst_polkit_agent.qml` asserting low-risk `actionId` selects PIN and high-risk selects password.
- [x] **Step 2:** Run it; expected FAIL (4 failures before the policy helper existed).
- [x] **Step 3:** Add `defaultLowRiskActions`, `isLowRiskAction()` and `preferredMethod()` to `services/PolkitService.qml`; derive `method` from the action ID.
- [x] **Step 4:** Add a Password/PIN selector, numeric validator and clear-on-submit to both II and Waffle polkit dialogs.
- [x] **Step 5:** Add `polkit.pinForLowRisk` config (default `false`).
- [x] **Step 6:** Run hosted tests (new test 4/4), UI contract test and QML compile check; expected PASS.
- [x] **Step 7:** Commit only these files.

### Task 7: Phase B — provisioning

**Files:**
- Create: `scripts/fido2/setup-polkit-pin.sh`
- Modify: `install.sh`
- Test: `install.sh --dry-run`

- [ ] **Step 1:** Create the provisioning script: back up and add `pam_u2f` to `/etc/pam.d/polkit-1`, disable the existing polkit agent autostart, `--check` and `--uninstall` modes.
- [ ] **Step 2:** Wire it into `install.sh` behind a flag, defaulting off.
- [x] **Step 3:** `install.sh` has no `--dry-run` flag. Verified instead with `bash -n install.sh`, `tests/test-cli-args.sh` and `tests/test-setup-polkit-pin.sh` (temp dirs only); expected PASS.
- [ ] **Step 4:** Commit only these files.

### Task 8: Verify, commit and push as dmitriy

- [ ] **Step 1:** Run the QML compile check, the hosted shell test suite and `tests/run-all.sh`; report actual output.
- [ ] **Step 2:** `git status` and confirm only plan files are staged candidates; the user's pre-existing modifications remain untouched.
- [ ] **Step 3:** `sudo -u dmitriy env HOME=/home/dmitriy git add` the exact files from Tasks 1–7; commit with a message covering both phases.
- [ ] **Step 4:** `sudo -u dmitriy env HOME=/home/dmitriy git push origin main`; report the result.
