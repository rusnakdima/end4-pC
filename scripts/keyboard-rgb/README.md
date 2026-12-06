# Keyboard RGB — system setup guide

The end4-pC theme ships a **keyboard colour** feature (Settings → Keyboard,
plus a sidebar brightness slider). This directory contains everything needed to
make it work on a machine — the root helper, an idempotent installer, a contract
test, and this guide.

The helper has two system backends:

* **LED class** — the kernel's `uniwill_laptop` driver exposes the keyboard as
  `/sys/class/leds/uniwill:multicolor:kbd_backlight` (newer kernels:
  `uniwill:rgb:kbd_backlight`; the older out-of-tree tuxedo-drivers release:
  `rgb:kbd_backlight`). This is the supported path on the current EAC kernel.
* **EC debugfs** — `qc71_laptop` with `debugregs=1` exposes the raw registers at
  `/sys/kernel/debug/qc71_laptop/ec`. This path also has the keyboard's rainbow
  bit, so the helper prefers it when it exists.

```
scripts/keyboard-rgb/
├── README.md                 ← this guide
├── kbd-rgb                   ← the root helper the theme calls (reference copy)
└── setup-keyboard-rgb.sh     ← install / --check / --uninstall
```

Related: `tests/test_kbd_rgb.sh` (contract test) and
`scripts/kbd-backlight-restore.sh` (shim for the old boot path).

---

## 1. The contract (what the theme expects)

`services/Brightness.qml` does **nothing** except shell out to a root helper and
parse one JSON line:

```bash
sudo -n /usr/local/bin/kbd-rgb probe
sudo -n /usr/local/bin/kbd-rgb set --color '#42a5f5' --brightness 100 --mode static
sudo -n /usr/local/bin/kbd-rgb set --color '#ffffff' --mode rainbow
sudo -n /usr/local/bin/kbd-rgb off
```

* Runs as the **theme user** with **NOPASSWD** sudo for exactly this one binary.
  Arguments are passed as an array, never through a shell.
* Output: **one line of JSON**, exit `0` on success and `1` on error —

  ```json
  {"ok":true,"available":true,"backend":"led","color":"#3da3f5",
   "levels":[12,32,48],"brightness":100,"brightnessLevel":4,
   "mode":"static","rainbow":false,"off":false,"whiteOnly":false,
   "rainbowSupported":false}
  {"ok":true,"available":true,"backend":"ec","color":"#3da3f5",
   "levels":[12,32,48],"brightness":100,"brightnessLevel":4,
   "mode":"static","rainbow":0,"off":false,"whiteOnly":false,
   "rainbowSupported":true,"status":128,"modeReg":0}
  {"ok":false,"error":"colour must be #RRGGBB (got 'red')"}
  ```

* `rainbowSupported` is `false` on the LED backend: the kernel driver exposes
  a static keyboard colour only. The Settings page hides the rainbow switch
  when it is false; the palette, brightness and wallpaper matching still work.

* `color` is the **closest colour the panel can actually display**, not the one
  requested — the page previews it so the UI can never disagree with the
  keyboard.
* `available:false` (exit 1) means no device: the theme shows a notice instead
  of pretending, and the sidebar slider hides itself.
* State lives in `/var/lib/ambxst/kbd-rgb.state` (`#RRGGBB brightness mode`) and
  is re-applied at boot by `kbd-rgb-restore.service`.

---

## 2. The paths that fail — and the two that work

The lightbar-focused paths were checked and ruled out:

| path | verdict |
|---|---|
| **qc71 lightbar LED class device** | `qc71_laptop` refuses to register one: `dmesg` says `failed to initialize led_lightbar submodule: -19`, because EC `SUPPORT_1` (0x0765) reads `0xa1` and **bit 6 is clear**. `/sys/class/leds/*lightbar*` can never exist. |
| **`uniwill:multicolor:status`** | This is the lightbar/status LED, not the keyboard: it maps onto registers 0x0749–4b. Writing it changes those registers and nothing you can see on this chassis. |
| **ITE8291 HID lightbar** | `tuxedo-drivers` ships `ite_8291_lb`, which binds USB IDs `048d:6010/7000/7001` — **no such device is enumerated** (`lsusb` shows only hubs, wireless, webcam; the single HID device is the touchpad). |
| **qc71 `lightbar_*` registers 0x0749–4b** | Correct for a lightbar. On this chassis there is none; writing them moves the registers and leaves the keyboard untouched. |

`board_name` is `X16C`, which also misses the DMI list in Tuxedo's
`uw_lightbar_init()` (`LAPQC71A`, `LAPQC71B`, …), so that path is gated off too.

The **keyboard** is a separate 1-zone RGB zone, reachable through either of two
interfaces:

### LED class (preferred on kernels that expose it)

The in-tree `uniwill_laptop` driver registers
`/sys/class/leds/uniwill:multicolor:kbd_backlight` (newer kernels call it
`uniwill:rgb:kbd_backlight`). It is the standard multicolor LED interface:

```bash
cat  /sys/class/leds/uniwill:multicolor:kbd_backlight/multi_intensity   # e.g. 0 50 50
cat  /sys/class/leds/uniwill:multicolor:kbd_backlight/max_brightness    # 4
```

* Per-channel intensity **0…50** (`multi_max_intensity` is `50 50 50`).
* Global brightness **0…4**; **brightness 0 is a true off** on this interface.
* **No keyboard rainbow.** The `rainbow_animation` platform attribute belongs
  to the lightbar, not the keyboard. The Settings switch is hidden when the
  helper reports `rainbowSupported:false`.
* Writing `0 0 0` is documented to fall back to a faint white, so the helper
  keeps a non-zero colour and uses brightness 0 for Off.

On this machine the driver is blacklisted by `tuxedo-drivers` and this chassis
is not in its DMI table, so the helper loads it explicitly with
`modprobe uniwill_laptop force=1`. It does that on the first probe, which also
makes the boot-restore unit self-healing.

### EC debugfs (fallback, and the only path with rainbow)

The raw register map, documented in `tuxedo-drivers`
(`uniwill_interfaces.h` / `uniwill_leds.h`):

| address | meaning |
|---|---|
| `0x0769` | keyboard **red**, 0…50 in the EC (0…255 from the caller) |
| `0x076a` | keyboard **green** |
| `0x076b` | keyboard **blue** |
| `0x0767` | mode: `0x20` = **latch the colour**, `0x80` = rainbow |
| `0x078c` | status: bits 7-5 = **brightness 0…4**, `0x10` = **latch**, bit 0 = white-only |

Conversion is the driver's own: `level = value * 200 / (255 * 4)` → **0…50**.

These are reached through the raw EC file the driver exposes with
`debugregs=1`, which is root-only:

```
/sys/kernel/debug/qc71_laptop/ec     # offset = EC address, 0x0760..0x078f used here
```

**Proof it is the right place:** before any of this work the registers read
`(0, 50, 50)`, which is exactly `tf_convert_rgb_range` of `(0, 255, 255)` —
the cyan the keyboard was showing.

### Three EC traps the helper exists to avoid

1. **The colour must be latched.** Writing `0x0769-6b` alone does nothing
   visible; `0x0767` has to be written with `0x20` afterwards. The EC clears
   that bit itself once it has taken the colour, so it must be re-sampled rather
   than cached.
2. **Brightness must be latched too.** Bits 7-5 of `0x078c` only take effect
   when `0x10` is set in the same write. Change them without it and *nothing
   happens* — which is exactly why editing the raw register looks like it
   "does not work".
3. **Never write `0,0,0`.** The EC treats it as "use my defaults" and lights the
   panel itself. Black is therefore the lowest level that holds (`1,1,1`).

### Known limits of this hardware

* **51 colour steps per channel** (0…50), so ~132 k colours rather than 16.7 M.
* **Brightness is 4 steps** (25/50/75/100 %). The field is 3 bits wide but the
  driver caps it at `UNIWILL_KBD_BRIGHTNESS_MAX_1_ZONE_RGB = 0x04`.
* **The EC backend has no true "off".** Brightness `0` is rewritten by the EC
  back to its default within ~2 s, and so is the
  `CTRL_2_SINGLE_COLOR_KBD_BL_OFF` bit in `0x078c`. "Off" therefore means
  *darkest achievable* (`1,1,1` at level 1), which the helper reports as
  `"off":true`.
* **The LED backend has a true off** (brightness 0) but **no keyboard rainbow**;
  the lightbar's `rainbow_animation` attribute does not touch the keyboard.

---

## 3. Quick install

```bash
cd end4-pC/scripts/keyboard-rgb
sudo ./setup-keyboard-rgb.sh                  # defaults: user = whoever ran sudo
sudo ./setup-keyboard-rgb.sh --user dmitriy   # explicit theme user
./setup-keyboard-rgb.sh --check               # verify (works unprivileged)
sudo ./setup-keyboard-rgb.sh --uninstall      # full rollback
```

| # | piece | path |
|---|---|---|
| 1 | helper | `/usr/local/bin/kbd-rgb` (byte-exact from `./kbd-rgb`) |
| 2 | sudoers | `/etc/sudoers.d/zz-kbd-rgb` — NOPASSWD for that one binary |
| 3 | boot unit | `/etc/systemd/system/kbd-rgb-restore.service` |
| 4 | legacy | removes `kbd-backlight-restore.service` (it wrote to a sysfs LED this machine never had) and turns `/usr/local/bin/kbd-backlight-restore.sh` into a delegating shim |
| 5 | driver | loads `uniwill_laptop force=1` (the keyboard LED interface) and installs `/etc/modprobe.d/zz-kbd-rgb.conf` with that option |
| 6 | fallback | verifies the LED interface, or `qc71_laptop` with `debugregs=1`, whichever the kernel provides |

The sudoers file is named `zz-` on purpose: sudoers uses the **last** matching
entry, so it must sort after any earlier `user ALL=(ALL) ALL`.

---

## 4. Using it

In the shell: **Settings → Keyboard** gives a palette (16 hues × 8 lightness
rows — click a cell to apply it), a brightness slider, a rainbow toggle (only
when the active backend exposes it) and *Match the wallpaper colour*.

Wallpaper matching deliberately reuses the mechanism the shell's dynamic
appearance already runs on rather than sampling the wallpaper itself.
`MaterialThemeLoader` holds a `FileView` with `watchChanges` over the generated
theme file, so when matugen regenerates the palette it rewrites
`Appearance.colors`; the keyboard listens to **that same object** the rest of
the shell follows, which means it changes exactly when, and because, everything
else changes. matugen emits several changes per wallpaper, so those are
debounced, and a write is skipped when the snapped colour has not changed.

Which role of `Appearance.colors` is used is a setting (*Accent role*: primary
active, primary, secondary, tertiary) — the default is `colPrimaryActive`,
because plain `colPrimary` is a tone chosen to sit on a UI surface and reads as
washed out on a keyboard. The followed colour keeps that role's **hue and
lightness** but is taken at **full saturation** (`hardwareColour()`), which is
what the palette's lower rows show. A colour picked by hand is sent as chosen
and turns the switch off, since one option now governs the source.

---

## 5. Troubleshooting

**The page says no device.**
```bash
./setup-keyboard-rgb.sh --check
```
It reports whether the `uniwill_laptop` LED interface or the qc71 EC file is
present, plus any missing helper/sudoers/boot-unit piece. `sudo -n` cannot
prompt from a background process, so a missing sudoers rule shows up as
`sudo: a password is required` in the page's error box.

**Check which backend is active:**
```bash
sudo -n /usr/local/bin/kbd-rgb probe
ls /sys/class/leds/ | grep kbd_backlight
modinfo uniwill_laptop | head
```

**Inspect the registers directly (EC backend only):**
```bash
sudo -n /usr/local/bin/kbd-rgb dump        # mode / red / green / blue / status
```

**Colours do not change although the registers do.**
Check `modeReg` in `probe`: bit `0x20` must be settable. If the EC clears it
without applying, the colour write raced ahead of it — the helper already writes
colour first, latch second, which is the order the driver uses.

**After a kernel update the helper stops finding a device.**
On an EAC/CachyOS kernel the qc71 debugfs file may be absent; the in-tree
`uniwill_laptop` LED is the fallback. `kbd-rgb` tries
`modprobe uniwill_laptop force=1` on the first probe. If that fails because the
kernel has neither driver, `--check` names what is missing. When the EC path is
in use, the file only exists with `debugregs=1`: check
`/etc/modprobe.d/qc71_laptop.conf` still has
`options qc71_laptop debugregs=1` and reboot.

---

## 6. Tests

```bash
bash tests/test_kbd_rgb.sh
```

Hermetic: it injects a synthetic EC image through `KBD_RGB_EC` and a synthetic
LED directory through `KBD_RGB_LED_DIR`, so it never touches hardware and needs
no root. It asserts the contract above for both backends — one valid JSON line
per call, exit codes, the 0…50 conversion, the 1…4 brightness steps (plus the
LED's true brightness-0 off), the `0x20` colour latch, black-never-`0,0,0`,
rainbow (EC) and its rejection (LED), state round-trip, and that the installed
helper is byte-identical to the repo copy.

Shell-wide: `./tests/run-qml-tests.sh`.
