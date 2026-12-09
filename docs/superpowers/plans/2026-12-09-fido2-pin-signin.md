# TPM PIN sign-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a separate, TPM-backed short PIN to end4-pC's lock screen and themed polkit prompts.

**Architecture:** `pam_exec.so expose_authtok` hands the typed PIN to a helper that verifies it against a TPM-sealed object. The lock screen uses a third `PamContext`; polkit reuses the repo's existing `PolkitService` and dialogs. The theme never stores the PIN.

**Tech Stack:** QML / Quickshell 0.3.1, PAM (`pam_exec`), TPM 2.0 (`tpm2-tools`), bash.

**Spec:** `docs/superpowers/specs/2026-12-09-fido2-pin-signin-design.md`

## Global Constraints

- Never store, log, or forward typed PIN/password text.
- TPM PIN must never be passed to `scripts/keyring/unlock.sh`.
- Config keys: `lock.security.pin.enabled` and `polkit.pinForLowRisk`, default `false`.
- Sealed objects: `/etc/tpm2-pin/`, root-only, mode `0600`.
- Helper: `/usr/local/bin/end4pc-tpm-pin`, mode `0755`.
- Do not stage the user's pre-existing uncommitted changes.
- Final commit and push run as dmitriy.

## Review Focus

- TPM PIN accidentally used for keyring unlock → guarded on `authMethod === Password`.
- Wrong PIN leaves no fallback → PAM failure returns to password.
- Missing TPM or failed helper → `pam_exec` failure falls back to password.
- Multi-turn conversation → input re-enabled on every prompt change.
- Two polkit agents → existing `PolkitService` extended, no second agent.

---

### Task 1: Verify TPM and PAM mechanism

- [x] Confirmed TPM 2.0 device, `tpm2-tools`, `pam_exec.so` present; no new packages needed.
- [x] Live check: `tpm2_createprimary` → `tpm2_create` with PIN auth → `tpm2_load` → `tpm2_unseal`: correct PIN exit 0, wrong PIN exit 3.
- [x] Confirmed `tpm2_unseal -p file:-` reads auth from stdin, so the PIN never appears on a command line.

**Ruling:** the original FIDO2 design was changed to TPM because the user has no FIDO2 key. No FIDO2-specific code remains.

### Task 2: LockContext PIN method and keyring guard

**Files:** `modules/common/panels/lock/LockContext.qml`, `LockScreen.qml`, `pam/pin.conf`, tests.

- [x] `authMethod` (`Password|Pin`), `pinText`, `pinPam` with `pam_exec` rule, `tryPinUnlock()`, failure fallback.
- [x] Keyring unlock guarded on Password.
- [x] `tests/test-tpm-pin-contract.sh` PASS; QML compile PASS.

### Task 3: Lock-screen method selector UI

**Files:** `modules/waffle/lock/WaffleLock.qml`, `modules/ii/lock/LockSurface.qml`.

- [x] Password/TPM PIN selector, numeric validator, submit buttons honour `pinMode`, shape chars use PIN length.
- [x] `tests/test-tpm-pin-lock-ui-contract.sh` PASS.

### Task 4: Settings and docs

- [x] `lock.security.pin.enabled` switch, config defaults, README TPM section.
- [x] `tests/test-tpm-pin-settings-contract.sh` PASS.

### Task 5: TPM enrollment and verification helpers

**Files:** `scripts/tpm-pin/enroll.sh`, `scripts/tpm-pin/verify.sh`, `tests/test-tpm-pin-enroll.sh`.

- [x] Enrollment creates sealed object, installs helper, flips config; `--check` idempotent.
- [x] Helper reads PIN from stdin, verifies via TPM, accepts correct and rejects wrong PIN.
- [x] Contract test with mocked tpm2 tools PASS.

### Task 6: Phase B — existing polkit service and dialogs

**Ruling:** the repo already has `PolkitService.qml` and II/Waffle dialogs; a second agent would double-register on D-Bus.

- [x] Low-risk policy, multi-turn prompt handling, supplementary messages, clear-on-submit.
- [x] `tests/shell-tests/tst_polkit_agent.qml` 4/4; `tests/test-polkit-pin-ui-contract.sh` PASS.

### Task 7: Phase B — provisioning

**Files:** `scripts/tpm-pin/setup-polkit-pin.sh`, `install.sh`.

- [x] Opt-in `--install/--check/--uninstall`, backups, config flag flip, `install.sh --setup-polkit-pin`.
- [x] No `--dry-run` in install.sh; verified with `bash -n`, `test-cli-args.sh`, `tests/test-tpm-pin-provisioning.sh`.
- [x] Contract tests PASS.

### Task 8: Review fixes and final verification

- [x] Fresh whole-branch review; Important findings fixed with RED→GREEN tests (`tests/test-tpm-pin-review-fixes.sh`).
- [x] QML compile check PASS; hosted suite 89 passed / 7 pre-existing flaky failures; new polkit test 4/4.
- [x] Commit and push as dmitriy.
