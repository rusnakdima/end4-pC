# TPM-backed PIN sign-in for end4-pC — Design

Date: 2026-12-09

## Intent and why

The user keeps a long account password but wants a short, *separate* code for
routine unlocks, Windows-Hello style. The code is verified by this machine's
TPM 2.0: it becomes the auth value of a sealed TPM object, so no PIN is stored
by the shell and the account password is untouched.

The work started as a FIDO2 design, but the user has no FIDO2 key. The machine
does have a TPM 2.0 (`/dev/tpmrm0`, Intel/Alder Lake) and `tpm2-tools`, so the
implementation was changed to a TPM-sealed PIN with `pam_exec` — no new
packages and no external hardware.

## Goals

- Password / PIN are distinct methods; PIN is not a password alias.
- PIN is typed into a field owned by the theme and passed straight to PAM/polkit.
- Any failure falls back cleanly to the password method.
- The PIN is never passed to `scripts/keyring/unlock.sh`.

## Non-goals / anti-goals

- No secret storage, logging, or forwarding by the theme.
- No SDDM greeter changes.
- No second polkit agent: the repo's `PolkitService` is extended instead.

## Constraints

- TPM 2.0 device and `tpm2-tools` present; `pam_exec.so` present.
- `pam_exec.so expose_authtok` passes the typed PIN to a helper on stdin.
- `pam_exec` runs `/usr/local/bin/end4pc-tpm-pin` as the *authenticating user*,
  so the per-user PIN directory and its `seal.pub`/`seal.priv` are owned by that
  user (dir `0700`, files `0600`), not root. `enroll.sh` and
  `set-pin-helper.sh` chown them; root can still read them, other users cannot.
- That user also needs TPM device access: `/dev/tpm0` / `/dev/tpmrm0` are group
  `tss`, mode `0660`, so the user must be in `tss` (or have an ACL). Without it
  every `tpm2_*` call in the verifier fails and PIN unlock is rejected even with
  the right PIN.
- TPM auth values accept `file:-` (stdin), so the PIN never appears on a
  command line or in a file.
- The primary key is derived deterministically from the owner hierarchy, so
  the sealed object can be reloaded after reboot without persisting handles.
- Repo is owned by `dmitriy:dmitriy`; pre-existing uncommitted files belong to
  the user and must never be staged by this work.

## Design — Phase A

- `modules/common/panels/lock/pam/pin.conf`:
  `auth sufficient pam_exec.so expose_authtok /usr/local/bin/end4pc-tpm-pin`
- `LockContext.qml`: `authMethod` (`Password|Pin`), `pinText`, a third
  `PamContext` (`pinPam`, `configDirectory: "pam"`, `config: "pin.conf"`),
  `tryPinUnlock()`. `onPamMessage` answers PIN prompts with `pinText` and
  clears it immediately; failure returns to Password and reports failure.
- `LockScreen.qml`: `unlockKeyring()` only for `authMethod === Password`.
- `WaffleLock.qml` / `ii/lock/LockSurface.qml`: Password/PIN method selector is
  always visible on first display — not gated on `lock.security.pin.enabled`.
  Numeric PIN field, submit buttons routed by `pinMode` (derived from
  `authMethod`). Password remains the default and still works with no PIN set up.
- `lock.security.pin.enabled` config key, default `false`: no longer hides the
  selector; it still controls/enables PIN enrollment and availability.
- `scripts/tpm-pin/enroll.sh`: reads the PIN interactively as root, creates a
  sealed object in the per-user `/etc/tpm2-pin/<user>/`, chowns the directory
  (`0700`) and `seal.pub`/`seal.priv` (`0600`) to the enrolling user so
  `pam_exec` can read them as that user, installs `verify.sh`, flips the config.
  `--check` is idempotent. `install.sh` adds the user to `tss` for TPM access.
- `scripts/tpm-pin/verify.sh`: reads PIN from stdin, recreates the primary,
  loads the sealed object, and calls `tpm2_unseal -p file:-`.

## Design — Phase B

- Extend the existing `services/PolkitService.qml`: low-risk action list,
  `isLowRiskAction()`, `preferredMethod()`, derived `method`, and input
  re-enable on every `isResponseRequiredChanged` / `inputPromptChanged`.
- Extend the existing II/Waffle polkit dialogs with a Password/TPM PIN
  selector, numeric validator, supplementary-message display, and
  clear-on-submit.
- `scripts/tpm-pin/setup-polkit-pin.sh`: opt-in, reversible provisioning that
  adds the `pam_exec` rule to `/etc/pam.d/polkit-1`, disables other polkit
  agent autostarts, and flips `polkit.pinForLowRisk`.

## Verification performed

- Live TPM check on this machine: correct PIN unseals (exit 0), wrong PIN fails
  (exit 3), object survives reload from deterministic primary.
- Mocked shell contract tests for enrollment, verification, provisioning,
  lock/polkit UI state, and review regressions; plus
  `tests/test-tpm-pin-permissions.sh` for user-owned PIN storage and tss access.
- QML compile check and hosted shell suite.

## Final delivery

Commit and push as dmitriy: `sudo -u dmitriy env HOME=/home/dmitriy git ...`.
Stage only this work's files; the user's pre-existing uncommitted changes stay
untouched.
