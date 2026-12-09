# GUI credential management for end4-pC — Design

Date: 2026-12-09

## Intent

The user wants to set/change the TPM PIN and change the account password from
Settings, through a GUI, set only by them and verified through PAM/TPM rather
than hardcoded. Scope is the current user only.

## Current state

- `Config.options.commands.changePassword` opens a terminal running `passwd`.
- TPM PIN is set only by `scripts/tpm-pin/enroll.sh` in a terminal.
- `scripts/tpm-pin/verify.sh` resolves `/etc/tpm2-pin/${PAM_USER}` (with the
  legacy `/etc/tpm2-pin` fallback) and `pam_exec` runs it as that user, so PIN
  storage is already per-user and owned by that user.
- The repo already installs root helpers with per-user sudoers NOPASSWD rules
  (avatar apply, wallpaper sync), so that pattern is followed here.

## Goals / non-goals

- GUI flows under **Privacy & security → Credentials** for both secrets.
- Current secret is verified before a new one is accepted.
- Secrets are never hardcoded, logged, or stored by the shell; cleared after submit.
- Per-user PIN storage so another account cannot use or overwrite your PIN.
- No changes to SDDM, no second polkit agent, no Dock/Lock page restructure.

## Constraints

- `/etc/tpm2-pin` and `chpasswd` need root → two tiny root helpers, each with a
  sudoers NOPASSWD rule restricted to the invoking user. The helpers chown the
  PIN directory and seal to the user: `pam_exec` runs the verifier as the
  authenticating user, who must be able to read them.
- `pam_exec` exports `PAM_USER` (verified in this environment), so the PIN
  verifier can select `/etc/tpm2-pin/$PAM_USER`.
- The same user needs TPM device access: `/dev/tpm0` / `/dev/tpmrm0` are group
  `tss`, mode `0660`, so the user must be in `tss` (or have an ACL); without it
  every `tpm2_*` call in the verifier fails and PIN unlock is rejected even with
  the right PIN. `install.sh` adds the user to `tss`.
- Quickshell `Process.exec({ environment: {...}, command: [...] })` is used to
  hand the new secret to a helper without putting it on a command line.
- Existing enrollment at `/etc/tpm2-pin/seal.pub|priv` must keep working: the
  verifier falls back to that legacy path when the per-user path is absent.

## Approaches

1. **Root helpers + GUI dialogs (chosen).** Matches the repo's existing helper
   pattern; small, auditable helpers; no service daemon. Cost: two sudoers
   rules — the user can already run those helpers as root, which is equivalent
   to permission to change their own credentials.
2. **D-Bus system service** — rejected: a persistent privileged daemon is a
   larger attack surface than two one-shot helpers.
3. **Run `passwd`/`enroll.sh` in a terminal from Settings** — rejected: that is
   the status quo the user wants to replace.

## Design

### Per-user PIN storage

- `/etc/tpm2-pin/<user>/` mode `0700`, `seal.pub`/`seal.priv` mode `0600`, owned
  by that user (not root) — `pam_exec` runs `verify.sh` as the authenticating
  user, so the user must be able to read the seal; root can still read, other
  users cannot. `enroll.sh` / `set-pin-helper.sh` chown them.
- `verify.sh` resolves:
  `PIN_DIR=${END4PC_TPM_PIN_DIR:-/etc/tpm2-pin/${PAM_USER:-$(id -un)}}`,
  falling back to `/etc/tpm2-pin` if the per-user dir has no seal.

### Root helper: `end4pc-set-pin`

- Args: `user`, `--current` (optional old PIN via stdin) and new PIN via stdin.
- Verifies the current PIN against the existing sealed object when present,
  then creates a new sealed object in `/etc/tpm2-pin/<user>/`, chowns the dir
  and seal to `user`, and installs the verifier. PIN never appears on a command
  line or in a file.
- Installed by `install.sh` together with a sudoers rule:
  `<user> ALL=(ALL) NOPASSWD: /usr/local/bin/end4pc-set-pin`.

### Root helper: `end4pc-set-password`

- Reads the new password from stdin, writes `<user>:<password>` to `chpasswd`.
- sudoers rule: `<user> ALL=(ALL) NOPASSWD: /usr/local/bin/end4pc-set-password`.
- The GUI verifies the **current** password through a `PamContext` (service
  `login`) before invoking the helper.

### GUI

- New "Credentials" section in `modules/ii/settings/pages/PrivacySecurityConfig.qml`
  with two buttons: "Change password", "Change TPM PIN".
- A shared dialog component with fields: current secret, new secret, confirm
  new secret. `echoMode: TextInput.Password`, `ImhSensitiveData`.
- On submit: verify current secret → call the matching helper with the new
  secret via `Process.exec({ environment: ... })` → clear all fields and close.
- Failure shows an inline error; no secret remains in QML properties.

### Tests

- Helper contract tests with mocked `tpm2_*`/`chpasswd`.
- Real PAM test extended to per-user PIN dir with a throwaway object;
  `tests/test-tpm-pin-permissions.sh` checks user ownership and tss access.
- QML compile check and hosted settings tests.

## Final delivery

Commit and push as dmitriy; stage only this work's files.
