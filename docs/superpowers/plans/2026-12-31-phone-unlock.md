# Android Phone Unlock Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Enable verified Android authentication on this Arch desktop without replacing password access.

**Architecture:** Test PulseUnlock locally for SDDM and Quickshell separately. Evaluate BLuELock only inside a running session. Integrate verified capabilities rather than creating a new authentication provider.

**Tech Stack:** Android, BlueZ, Linux PAM, SDDM, Quickshell/QML.

**Spec:** [Approved design](../specs/2026-12-31-phone-unlock-design.md)

## Global Constraints

No Forge app, global PAM edits, sudo, Polkit, SSH or disk changes. Keep existing password, fingerprint and PIN paths. Never record passwords, pairing data or biometric material. Require local owner participation for enrollment and recovery.

## Review Focus

- Phone unavailable: password remains usable.
- Late approval: never authorize a subsequent lock or power action.
- Manual lock: distinguish continuous proximity from return-only behavior.
- Cold boot: no dependency on a logged-in user service for SDDM.
- Revocation: removed phone cannot authenticate.

---

### Task 1: Establish recovery and pair

- [ ] Run `adb get-state` after owner authorization; expect `device`. Alternatively use Google Play directly without USB debugging.
- [ ] Check the [vendor requirements](https://meis-apps.com/pulse-unlock/how-to-install) against `uname -m`, `ldd --version` and `ldconfig -p | grep libcrypt.so.1`. Verify release provenance and review the matching installer’s PAM targets before running. Stop if unrelated services cannot be excluded.
- [ ] Have owner verify a second TTY login and keep a recovery terminal open. Save `/etc/pam.d` with `cp -a` into a unique root-only backup directory; record new files separately.
- [ ] Install the vendor Android app via Play and desktop package as the desktop user. Enable only scoped components. Owner pairs over local Bluetooth or LAN and enters credentials directly in the app. Run the vendor unlock test with approval, rejection and phone offline before locking.

### Task 2: Validate each authentication surface

- [ ] Check `modules/common/panels/lock/LockContext.qml` and `modules/ii/lock/LockSurface.qml` against the provider's PAM conversation. Test with a dedicated service first. If unsupported, evaluate [NectarLink’s Quickshell integration](https://nectarlink.org/docs/linux-phone-unlock) separately; do not change shared login policy.
- [ ] Add a regression case in `tests/test-phone-unlock.sh` for cancellation on password/PIN entry and resetting the lock. Run `bash tests/test-phone-unlock.sh` before and after adding an optional phone action; expect failure then success. Accept approval only for the current lock and Unlock action. Test stale approval, wrong account, cancellation, password, PIN and fingerprint with owner present.
- [ ] Enable only the supported SDDM integration in `/etc/pam.d/sddm`. Compare `diff -ru "$backup/pam.d" /etc/pam.d` against intended changes. With owner approval after saving work, test cold boot with phone absent, then biometric approval before desktop startup.

### Task 3: Proximity and settings

- [ ] Review [BLuELock](https://github.com/LeR1f/BLuELock) for authenticated device checks and compatibility with the actual locker. Reject RSSI/address-only authorization. If compatible, test foreground operation before autostart: phone nearby during manual lock, departure, return, radio off and suspend/resume. Record unsupported cases.
- [ ] Extend `tests/test-phone-unlock.sh` to check disabled defaults and unavailable providers. Confirm failure before adding guarded controls to `modules/ii/settings/pages/LockConfig.qml` and preferences in `modules/common/Config.qml`. Show actual provider status and warn before continuous unlocking. Re-run the test and verify switching modes stops the previous provider.
- [ ] Add an optional setup/removal entry in `install.sh` only for verified integrations. Run `bash -n install.sh` and `bash tests/test-tpm-pin-contract.sh`; expect exit 0. Document supported modes and removal in `docs/phone-unlock.md`.

### Task 4: Recovery and handoff

- [ ] Revoke pairing and verify the old phone cannot unlock. Disable proximity, remove only newly added service files, restore changed PAM files from backup, then remove unused modules. Verify password login and no unexpected PAM differences.
- [ ] Re-enable only passing modes with owner re-enrollment. Repeat unlock and offline fallback. Report results by surface, disable USB debugging when finished, and give the owner the backup location.
