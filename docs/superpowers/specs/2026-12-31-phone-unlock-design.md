# Android unlock for end4 and SDDM

Use existing Android and Linux products on Arch. Prefer PulseUnlock local biometric approval for SDDM and the Quickshell locker. NectarLink is a locker-only fallback: it requires an active user session. Evaluate BLuELock separately for automatic proximity, including immediately after a manual lock. Its user service is not a pre-login provider. Report unsupported combinations rather than simulating them. Defer custom Forge development.

Expose only verified modes in end4, opt-in per device. Explain that nearby access can undo manual locking. Preserve password, PIN and fingerprint recovery; leave sudo, Polkit, SSH and disk encryption alone. No plaintext credentials, no identity based on signal strength alone. Pairing and biometric confirmation happen locally with the owner. Test recovery before deploying.

## Distance and recovery

The owner selected configurable manual approval, automatic nearby unlock, nearby biometric prompts and distance-restricted F8. The target is approximately one meter. Keep manual approval available independently. Do not use a connected flag, missing measurements, or classic Bluetooth RSSI zero as proof of proximity. Require a repeatable difference between nearby and distant samples, including with the phone screen off. Distance alone must never substitute for device authentication. Automatic locking on departure remains off unless explicitly enabled.

The lock watchdog must reconfirm an unhealthy live lock and recheck its marker after IPC before restarting Quickshell. If the owner has unlocked during the check, leave the session alone. Preserve recovery when the shell actually dies.

## Approved first proximity mode

On an already locked end4 session, offer one automatic PulseUnlock request when the paired Android phone is nearby. The phone owner must approve; the detector can only request the same authentication as F8. Do not activate proximity-only unlock or gate F8 on signal strength. Keep the Bluetooth address in the desktop user's private configuration, never in source control.

Use fresh low-energy readings, not classic Bluetooth or cached values. On this device, the median signal near one meter was −69 dBm. Require two windows at or above that level out of the last three, including the newest. Clear history on a reading at or below −73 dBm, disconnect or suspend gap. Some readings at two meters overlap the one-meter range, so this is a prompt heuristic, not a security boundary.

## Walk-away locking

The owner opted into auto-lock, including when Bluetooth is turned off on the phone. Only arm after a nearby observation in the current unlocked session. Presence is a live paired Bluetooth connection or a fresh strong LE reading from the paired device. The helper polls fresh BlueZ state at each scan boundary because BlueZ only emits RSSI changes when the value changes; missing events are not proof of departure. After arming, a fresh reading below the strong threshold starts the fast departure timer even while the classic connection persists; missing scan windows keep that timer running once started, but silence alone never starts it, so a stopped beacon service cannot lock a nearby phone. A fresh strong reading cancels the timer and no strong reading for the weak delay locks. A dropped connection uses the loss delay unless a fresh strong reading returns. Both delays are adjustable. Unpaired/removed devices, adapter power-off, missing scan samples and scanner errors never lock; the shell retries without locking. Cancel the watcher on lock and create a fresh, unarmed one after unlock. Presence is also sent to the Idle service to inhibit idle sleep and idle lock while the trusted phone is connected or nearby, independently of the manual Keep awake toggle. Do not change how the session authenticates.

## Subsequent hands-free opt-in

The owner subsequently opted into hands-free authentication, accepting that a 1 m target is approximate and that Bluetooth cannot enforce a 1.5 m maximum. This replaces the earlier restriction on unattended authentication only for the dedicated end4 unlock action, not login, power actions or administrative prompts. Retain manual F8.

Require a fresh manufacturer-data event from the paired phone and confirm that its current RSSI is strong (at least −70 dBm) before starting the separate end4-beacon PAM transaction. Do not count cached advertisements alone, a signal or a probe exit. BlueZ may update RSSI without repeating it in the same PropertiesChanged event, so after a fresh advertisement the helper may read the paired device's current RSSI from BlueZ. Only a successful, current PAM transaction for the desktop account may unlock. The vendor verifier uses the account's private enrollment. Do not print, store in Git or forward enrollment data. Keep hands-free off by default on other installations.

The verifier's 600 ms scan missed most advertisements; the tested configuration uses 2000 ms in the account's private file and a 4 second command bound. A missed verification, scanner failure or PAM error schedules a fresh probe after a delay instead of ending hands-free for that lock. Typing, manual authentication, security loss and disabling the mode still invalidate the probe and pending attempt without retrying.
