# FIDO2 PIN sign-in for end4-pC — Design

Date: 2026-12-09

## Intent and why

The user keeps a long account password but wants a short, *separate* code for
routine unlocks, Windows-Hello style. The code is the FIDO2 security key's own
PIN: the shell collects the digits and hands them to PAM, the key verifies them.
No new secret is stored by the theme and the account password is untouched.

Phase A puts this on the Quickshell lock screen. Phase B brings the same choice
to pkexec/polkit prompts, drawn by the theme as the **registered** polkit agent.
The SDDM greeter (phase C) is explicitly out of scope: its `sddm.login()` path
cannot easily do multi-step FIDO2 conversations from QML.

## Goals

- Password / PIN / fingerprint are distinct methods; PIN is not a password alias.
- PIN is typed into a field owned by the theme and passed straight to PAM/polkit.
- Any failure falls back cleanly to the password method.
- The FIDO2 PIN is never passed to `scripts/keyring/unlock.sh` (that script
  expects the account password).

## Non-goals

- No secret storage, logging, or forwarding by the theme.
- No changes to the SDDM greeter.
- No new lock mechanism; the existing `WlSessionLock` path stays.

## Anti-goals

- PIN text reaching the keyring unlock path.
- A failed PIN leaving the lock screen with no working fallback.
- Registering the theme's polkit agent while the system agent is still running.

## Constraints

- FIDO2 key with a PIN already set; `pam-u2f` / `libfido2` installed.
- `pam_u2f` supports `pinverification=1`; PIN and touch are a multi-step PAM
  conversation. Quickshell `PamContext` emits `pamMessage` per prompt and can
  `respond()` to each (verified against v0.3.1 docs).
- Quickshell `PolkitAgent`/`AuthFlow` supports multi-turn conversations and
  `actionId`-based policy (verified against v0.3.1 docs).
- Repo is owned by `dmitriy:dmitriy`; pre-existing uncommitted files belong to
  the user and must never be staged by this work.

## Approaches considered

1. **Lock screen first (A), then polkit (B) — chosen.** Smallest surface,
   follows the existing fingerprint `PamContext` pattern; each phase ships and
   tests independently.
2. **All surfaces at once** — rejected: SDDM has multi-step PAM constraints.
3. **Software PIN** — rejected by the user: it would store a second, weaker
   password on disk.

## Design — Phase A

- `modules/common/panels/lock/pam/pin.conf`:
  `auth sufficient pam_u2f.so authfile=/etc/fido2/u2f_keys cue pinverification=1 userverification=0`
- `LockContext.qml`: `authMethod` (`Password|Pin`), `pinText`, a third
  `PamContext` (`pinPam`, `configDirectory: "pam"`, `config: "pin.conf"`),
  `tryPinUnlock()`. `onPamMessage` answers PIN prompts with `pinText`, ignores
  cue-only messages, and clears `pinText` immediately after use. Success emits
  `unlocked()` carrying `authMethod`; failure clears and falls back.
- `LockScreen.qml`: call `unlockKeyring()` only when `authMethod === Password`.
- `WaffleLock.qml` and `ii/lock/LockSurface.qml`: method selector above the
  input; PIN mode uses numeric input, dot placeholder "PIN", Enter submits via
  `tryPinUnlock()`.
- `lock.security.pin.enabled` config key, default `false` until enrolled.
- `scripts/fido2/enroll.sh`: checks key PIN, runs `pamu2fcfg
  --pin-verification`, writes root-owned `/etc/fido2/u2f_keys` (0600), flips
  the config. `--check` mode for idempotency.

**Spike:** confirm `PamContext` completes the multi-turn PAM conversation. If
not, use a tiny helper process and re-plan before continuing.

## Design — Phase B

- Extend the **existing** `services/PolkitService.qml` (it already registers
  Quickshell's `PolkitAgent` — a second agent would double-register on D-Bus).
  Add `defaultLowRiskActions`, `isLowRiskAction()`, `preferredMethod()` and a
  derived `method` property.
- Extend the existing themed dialogs (`modules/ii/polkit/PolkitContent.qml`,
  `modules/waffle/polkit/WPolkitContent.qml`) with a Password/PIN selector, a
  numeric validator for PIN mode, and clear-on-submit. `AuthFlow.submit()` is
  reached through `PolkitService.submit()`; multi-turn is already handled by
  the existing `interactionAvailable` connection.
- Policy: low-risk `actionId` list offers PIN first; high-risk ones default to
  password. Configurable list.
- Provisioning: installer helper adds `pam_u2f` to `/etc/pam.d/polkit-1` and
  disables the existing agent's autostart, with backups and `--check`.

## Verification

- QML compile check on every changed QML file.
- Pure-logic shell test for method/state transitions and the keyring guard.
- Shell contract test for enrollment script behaviour with mocked `pamu2fcfg`.
- Installer `--dry-run` for phase B provisioning.
- Full hosted shell test suite unchanged from baseline.

## Final delivery

Commit and push **as dmitriy**: run git with `sudo -u dmitriy env
HOME=/home/dmitriy git ...`. Both root and dmitriy authenticate to GitHub as
`rusnakdima`; repo-local identity is `Dmitriy303 <rusnakdima03@gmail.com>`.
Stage only files created/modified by this work — never `git add -A`.
