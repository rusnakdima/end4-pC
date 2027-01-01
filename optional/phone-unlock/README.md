# Phone approval for the end4-pC lock screen

This optional integration adds **only** `/etc/pam.d/end4-phone`. It does not
install PulseUnlock, change helper permissions, enroll a device, start a daemon,
or edit other PAM services. The file is system-wide, not a per-user access
rule. The target user selects the provider permissions to check.

## Before installing

Have an administrator review and provision PulseUnlock from a trusted source.
This integration expects regular files at these exact paths:

| File | Owner:group | Mode |
| --- | --- | --- |
| `/usr/bin/pulseunlock` | `root:root` | `0755` |
| `/usr/lib/security/pam_pulseunlock.so` | `root:root` | `0644` |
| `/usr/local/sbin/pcbu_auth` | `root:<username>` | `4750` |

The helper runs with elevated privileges. Use a non-root desktop account
with a same-name primary group. Verify that no other users have access to
that group and that the files and parent directories are administrator-controlled.
The installer checks file metadata, not vendor authenticity or group membership
of other accounts. Do not widen permissions to work around a failed check.

Use the vendor CLI (`pulseunlock --help`) and companion phone app to pair
the intended account according to your vendor version. Keep pairing material
private. This installer neither reads nor validates enrollment.

Vendor setup tools may configure additional login services. If selective
provisioning is unavailable, stop and ask an administrator to review the
vendor installation. This integration cannot limit or undo vendor changes.

## Install and test

From the checkout, as the desktop user, run:

```sh
sudo ./optional/phone-unlock/install-phone-unlock.sh --install --target-user "$(id -un)"
```

This assumes the updated lock screen is already deployed. For a **full desktop
installation** instead, add `--with-phone-unlock` to `./install.sh`. A failed
add-on warns without stopping the full install. Plain installation skips it.

Keep a working password and recovery session available. Check **Request phone
approval (F8)** in lock settings, then lock the session normally. With the
unlock fields empty, press **F8** and deny the request; the screen should stay
locked. Try again and approve only your own request. **Esc** cancels. Confirm
password unlock still works. Phone approval does not supply a keyring password.

## Optional nearby approval prompt

Proximity is off by default. It can **request biometric approval**, never
unlock the session by itself. Test manual F8 approval first.

1. Install Python 3, `python-gobject` (Gio/GLib) and BlueZ. The desktop user
   needs permission to discover devices through BlueZ. Power on the Bluetooth
   adapter, pair the phone in Bluetooth settings as well as in PulseUnlock,
   and keep a Bluetooth LE advertiser running on the phone, including while
   its screen is off.
2. As the desktop user, create `~/.config/end4-phone/` with mode `0700`.
   In `~/.config/end4-phone/address` (mode `0600`), enter just the phone's
   paired Bluetooth address from BlueZ: six colon-separated hexadecimal
   octets on one line. Use the resolved identity, not a rotating advertisement
   address, device name or UUID. Keep this file private and out of Git.
3. In **Lock screen → Security**, enable the nearby approval switch under
   **Request phone approval (F8)**. Lock the session and bring the phone
   close. Deny the first prompt and verify that the session stays locked.
   Approve only requests you initiated.

The unprivileged helper uses two-second LE scans with short gaps. It needs
fresh readings of at least −69 dBm in two of the last three scan windows,
including the latest. A reading at or below −73 dBm, a disconnect or a
suspend gap resets the history. It does not change persistent Bluetooth
settings. The thresholds are calibrated for one setup, not a distance
guarantee. Walls, pockets, adapter hardware, background advertising limits
and other active scans can delay, suppress or trigger prompts unexpectedly.
If BlueZ cannot resolve the advertiser to the paired device, use **F8**.

To opt out, turn off the nearby switch and optionally delete the local
address file. Manual **F8** remains available.

## Optional walk-away detection

The walk-away detector uses the same paired phone, address file and LE
advertiser. To test detection alone as the desktop user, run from the checkout:

```sh
/usr/bin/python scripts/lock/phone-near.py --away 10 20
```

Each process starts unarmed. Keep the phone close until it meets the nearby
rule above, then walk away or switch off Bluetooth **on the phone**. The helper
writes `present` and `absent` lines as the phone's presence changes; the shell
uses them to inhibit idle sleep/lock while the phone is nearby. It prints
`away` once and exits successfully only when either confirmed condition holds:

- Once armed, a fresh reading below the strong threshold (below −69 dBm)
  starts the fast departure timer even while classic Bluetooth reports
  Connected: yes. Missing scan windows keep that timer running once started,
  but silence alone never starts it, so a stopped beacon service cannot lock
  a nearby phone. A fresh strong reading cancels the timer; if none returns
  for the weak delay (10 seconds by default, 5 in the current profile), lock.
  This works at 2–3 m while BLE advertisements are sparse.
- If the paired Bluetooth connection drops, a fresh strong reading still
  cancels the timer; otherwise lock after the loss delay (20 seconds by
  default, 5 in the current profile). Weak readings while disconnected use
  the weak delay.

Missing scan samples never lock when the trusted device cannot be resolved:
an unpaired or removed device, a powered-off adapter, scanner errors and a
helper started with no trusted device exit without locking and are retried
by the shell. A stopped beacon service produces no readings and therefore cannot
start an auto-lock; restart the phone app to restore hands-free/away detection. The two
arguments are the weak and loss delays in seconds, each an integer from 5 to
120. Detection runs at scan boundaries, so allow an extra scan cycle.
**Ctrl+C** cancels. The helper never locks directly. A new watcher after a
manual unlock cannot request a lock until the phone is connected or seen
nearby again. Suspend gaps discard arming.

While the phone-present signal is active, the end4 shell also holds the same
idle inhibitor as the **Keep awake** toggle, so the configured idle lock does
not fire while the trusted phone is connected or nearby. Manual Keep awake
remains independent.

## Optional hands-free authentication

This is separate from PulseUnlock. It requires the paired **BLE Proximity
Beacon** Android app to be advertising, not just nRF Connect. The desktop
setting is off by default. The F8 installer does not provision this provider.

The tested provider is [BLE Proximity PAM v0.3.2](https://github.com/Fantom1901/ble-proximity-pam/releases/tag/v0.3.2).
Its stock module assumes one root-only configuration for the machine. For
end4, the separate `end4-beacon` service instead uses a root-owned vendor
`bleprox check` executable in `/usr/local/lib/end4-phone/`, **without setuid**.
The service restricts both the PAM target and calling user to the intended
desktop account, applies the lockout precheck and runs the CLI with the
account's absolute private `~/.config/end4-phone/beacon.toml` path (mode
0600). Do not add this service to shared PAM stacks. Do not print or share
the pairing QR code or configuration.

The helper's `--beacon` mode looks for a fresh strong LE reading (at least
−70 dBm) and a beacon field from the paired phone. This only initiates PAM.
The threshold is not a distance guarantee. A nearby phone can authorize
someone else at the keyboard, including immediately after a manual lock.
If the beacon stops, Android restarts, or reception is poor, use F8 or the
account password. Check that the Android beacon is active after reboot.

On the TECNO POVA 6, turning phone Bluetooth off while the beacon is running
crashes the stock v0.3.2 service (`BT Adapter is not turned ON`). After turning
Bluetooth back on, reopen **BLE Proximity Beacon** and tap **Start**. With
Bluetooth left on, the service survives screen-off when the app is exempt from
battery/background restrictions.

The vendor default `timeout_ms = 600` misses advertisements on this setup.
Use `timeout_ms = 2000` in the private configuration and allow the root CLI
call at least 4 seconds. The lock screen requires a fresh hint within its
5-second PAM window and retries after a missed verification or scanner error.

Disable hands-free mode before removing its dedicated PAM service. The
ordinary F8 approval and walk-away controls remain separate.

## Remove

```sh
sudo ./optional/phone-unlock/install-phone-unlock.sh --remove
```

Both operations refuse symlinks, changed contents or unexpected file ownership
or mode. Removal needs no provider and leaves pairing and vendor files intact.
Use the vendor's own process to revoke pairing or remove its software.
