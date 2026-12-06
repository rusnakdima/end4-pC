# ADR: Keyboard RGB driven through the system backends

- Status: Accepted (amended 2026-12-06: LED class backend)
- Date: 2026-11-15
- Supersedes: none

## Context

The fork needs the keyboard backlight colour to be settable from Settings, to
follow the wallpaper, and to work at the system level — because no LED
application can drive this machine's keyboard. Four candidate paths exist and
three of them are dead on this hardware:

* **The driver's own LED device.** `qc71_laptop` refuses to register one:
  `dmesg` reports `failed to initialize led_lightbar submodule: -19`, because
  `led_lightbar.c` returns `-ENODEV` when `qc71_features.lightbar` is false,
  and EC `SUPPORT_1` (0x0765) reads `0xa1` — **bit 6 clear**. Forcing that gate
  open would only expose the *lightbar* (0x0749–4b), which `uw_lightbar_init()`
  further restricts to DMI board names (`LAPQC71A`, `LAPQC71B`, …) this machine
  does not have (`board_name` is `X16C`) — and this chassis has no lightbar at
  all.
* **ITE8291.** `tuxedo-drivers` ships `ite_8291_lb`, but it binds USB IDs
  `048d:6010/7000/7001`. `lsusb` shows no such device; the only HID device is
  the touchpad.
* **`uniwill_laptop`'s lightbar LED (`uniwill:multicolor:status`).** Loading
  it creates that device, but it maps onto the *same lightbar registers*, so
  writes land and nothing visible changes. It also pins EC 0x0741 (manual fan
  control) as a side effect, which has to be undone. The driver's separate
  `kbd_backlight` LED — added after this ADR — is the keyboard; see the
  2026-12-06 amendment below.
* **qc71's `lightbar_*` debugfs registers.** Writable and readable, but they
  are the lightbar, not the keyboard.

The keyboard is a 1-zone RGB zone addressed elsewhere in EC RAM. Its map is
documented in `tuxedo-drivers` (`uniwill_interfaces.h` / `uniwill_leds.h`) and
was confirmed empirically: before this work those registers read `(0, 50, 50)`,
exactly `tf_convert_rgb_range(0, 255, 255)` — the cyan the keyboard was
showing.

## Decision

1. **One root helper**, `/usr/local/bin/kbd-rgb`, talking to the raw EC file
   `/sys/kernel/debug/qc71_laptop/ec` (which only exists with `debugregs=1`).
   It prints exactly one line of JSON and exits 0/1; the shell calls it with
   `sudo -n` and never passes arguments through a shell. Sudoers grants that
   single binary and nothing else.
2. **No LED-class-device patch.** Rejected: the lightbar device is not the
   keyboard, so patching it would have produced a controllable LED for hardware
   this machine does not have. The in-tree driver's keyboard `kbd_backlight`
   device is used when the kernel exposes it — see the 2026-12-06 amendment.
3. **Reproduce the vendor driver's own sequence** instead of inventing one:
   colour conversion `value * 200 / (255 * 4)` (0…50 per channel), then the
   colour latch `0x0767 |= 0x20`, then brightness in `0x078c` bits 7-5 with the
   `0x10` latch. Both latches are mandatory — changing either register without
   its latch does nothing at all, which is why raw register pokes look broken.
4. **Never write `0,0,0`**: the EC treats it as "use my defaults" and lights the
   panel itself, so black is expressed as the lowest level that holds.
5. **No true off.** Brightness `0` and the off bit are both rewritten by the EC
   within ~2 s, so "off" means *darkest achievable* (level 1 on every channel)
   and `probe` reports that honestly.
6. **Wallpaper matching reuses `Appearance.colors`** — the object
   `MaterialThemeLoader` rewrites when matugen regenerates the palette — so it
   changes exactly when and because the rest of the dynamic UI changes. The
   role is configurable (default `colPrimaryActive`, because plain
   `colPrimary` is a UI-surface tone and reads as washed out on a keyboard),
   and the followed colour keeps that role's hue and lightness but is taken at
   full saturation, which is what the palette's lower rows show.
7. **One switch governs the source**: *Match the wallpaper colour*. A colour
   picked by hand is by definition not the wallpaper's, so it flips the switch
   off rather than letting two sources fight over the panel.

## Amendment 2026-12-06 — LED class backend

The EAC kernel used for gaming (7.3.7-2-cachyos-eac) does not carry the
out-of-tree `qc71_laptop` debugregs module, so the EC file is absent and the
whole feature reported "no device". The kernel's in-tree `uniwill_laptop`
driver, however, exposes the **keyboard** as a standard multicolor LED:

* `/sys/class/leds/uniwill:multicolor:kbd_backlight` (newer kernels:
  `uniwill:rgb:kbd_backlight`; the 4.25.2 out-of-tree tuxedo-drivers release:
  `rgb:kbd_backlight`), not to be confused with the lightbar's
  `uniwill:multicolor:status`;
* per-channel intensity 0…50, global brightness 0…4;
* brightness 0 is a **true off**;
* no keyboard rainbow (the `rainbow_animation` attribute is the lightbar's).

Decision update:

1. `kbd-rgb` prefers the EC backend when the debugfs file exists (it has the
   rainbow bit), and otherwise drives the kernel LED class device.
2. `setup-keyboard-rgb.sh` loads `uniwill_laptop force=1` (this X16C is not in
   the driver's DMI table and tuxedo-drivers blacklists it) and verifies either
   interface. The helper repeats that explicit modprobe on the first probe, so
   the boot-restore unit's `ExecCondition` is self-healing.
3. The LED backend reports `rainbowSupported:false`; `Brightness.qml` stores
   that and the Settings page hides the rainbow switch instead of offering a
   control that cannot work. The palette, brightness slider and wallpaper
   matching are unchanged.
4. The LED backend maps the theme's black/Off to brightness 0 (the LED driver
   cannot display `0,0,0`; it falls back to faint white). The EC backend keeps
   its darkest-achievable off.


## Diagram

```
Settings → Keyboard ──► services/Brightness.qml (kbMonitor, debounced 80ms)
                              │  sudo -n /usr/local/bin/kbd-rgb set --color …
                              ▼
                     /usr/local/bin/kbd-rgb        ← tests/test_kbd_rgb.sh
                              │  one JSON line
                 ┌────────────┴─────────────┐
                 │                          │
        EC file exists?                otherwise
                 │                          │
                 ▼                          ▼
   /sys/kernel/debug/qc71_laptop/ec   /sys/class/leds/uniwill:*kbd_backlight
   0x0769/6a/6b colour                 multi_intensity (0..50)
   0x0767 latch / rainbow              brightness (0..4, 0 = off)
   0x078c brightness + latch           no keyboard rainbow

MaterialThemeLoader ──watchChanges──► Appearance.colors ──onChanged──► follow
```

## Alternatives Considered

* **Patch `qc71_laptop` to register its LED device** — rejected; it registers
  the lightbar, and the lightbar does not exist on this chassis.
* **Drive `uniwill:multicolor:status`** — rejected; it is the same lightbar
  register block, plus a fan-control side effect.
* **Sample the wallpaper directly with `ColorQuantizer`** — rejected; it was a
  second, parallel mechanism beside the one the whole theme already uses, and
  it drifted from the UI's colour.
* **Bind wallpaper matching to a fixed Material role** — rejected in favour of
  a selectable role, because `colPrimary` is pale by design and the shade needs
  to be right on hardware.

## Consequences

* Requires a root helper and one sudoers rule, plus either the in-tree
  `uniwill_laptop` keyboard LED or `debugregs=1` in
  `/etc/modprobe.d/qc71_laptop.conf`. `--check` verifies the interfaces and
  reports which piece is missing; `sudo -n` cannot prompt from a background
  process, so a missing rule surfaces as `sudo: a password is required` in the
  page's error box.
* Colour fidelity is bounded by the hardware: **51 steps per channel** (~132 k
  colours) and **4 brightness steps** (25/50/75/100 %).
* Latency is bounded by the EC: **each byte costs a ~55 ms WMI round trip**, so
  the helper reads only the five registers it needs — a change takes ~0.7 s,
  down from 5.76 s when it read a 48-byte span twice. The LED backend writes
  two sysfs attributes and is faster; its brightness read-back can lag the
  store by ~250 ms, so verification retries for up to 1 s.
* A kernel update is fine on the Arch kernel: `qc71_laptop` is a DKMS package
  with `AUTOINSTALL=yes`. On the EAC kernel the in-tree LED interface is used
  instead; no DKMS build is needed.
* Removing the helper leaves the keyboard at whatever the EC/LED last held.

## Follow-up Validation

| Check | Result |
|---|---|
| `bash tests/test_kbd_rgb.sh` | PASS (EC and synthetic-LED contract cases) |
| `./tests/qml-compile-check.sh` | PASS |
| `./tests/run-shell-tests.sh` | 29/33; the 4 failures pre-date this work |
| `sudo -n kbd-rgb probe` as the theme user | `available:true`, colour matches the panel |
| Colour change round trip | 5.76 s → 0.72 s |
| Register-level proof | `0x0769/6a/6b` held `(0,50,50)` = the visible cyan |
| Fans after testing | `ctrl_1=0x80`, `fan_ctrl=0x80` (`FAN_CTRL_ADDR=0x0751`, never written), ~2300/2150 rpm |

## Implementation tasks (for /work)

1. System: `scripts/keyboard-rgb/kbd-rgb` helper + `setup-keyboard-rgb.sh`
   (helper, sudoers, boot unit, legacy-service cleanup, LED-driver load).
2. Service: rewrite `Brightness.kbMonitor` to call the helper, debounce, drop
   the post-write probe.
3. Settings: palette picker, brightness slider, rainbow toggle (hidden when
   the LED backend reports `rainbowSupported:false`), single wallpaper-match
   switch and accent-role selector.
4. Tests: `tests/test_kbd_rgb.sh`, hermetic via `KBD_RGB_EC` and
   `KBD_RGB_LED_DIR`.
5. Docs: `scripts/keyboard-rgb/README.md`, this ADR, `docs/plans/work/002`.
