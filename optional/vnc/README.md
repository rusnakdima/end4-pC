# end4-pC VNC (user-level)

A VNC server for the **existing** Hyprland session. It does not start a second
compositor, does not use VKMS, and does not touch `/etc`, seatd, PipeWire
runtime paths or the end4-pC shell configuration.

```text
remote client
   │  TLS VNC / SSH tunnel / Tailscale
   ▼
wayvnc  (systemd --user service)
   │  captures the existing monitor(s), injects input into the same seat
   ▼
Hyprland (single instance) ── Quickshell, PipeWire, lock screen
```

## What it supports

- All physical monitors as one stream (`-a`), one selected monitor (`-o`), or
  **adaptive** mode: one source monitor is resized to the resolution requested
  by the connected device (client-driven `SetDesktopSize`, portrait or
  landscape), with an orientation fallback for scale-only viewers such as
  RealVNC mobile, and restored when the last client disconnects.
- TLS/VeNCrypt authentication with a VNC password, or PAM (system password).
  A certificate-free RSA-AES mode is available for vncviewer only (see below).
- Bind to loopback, a Tailscale address, or another local address.
- Render cursor, FPS limit, GPU option, client resize control, view-only mode.
- Match the host keyboard layout, or override the XKB settings.
- Runtime output switching and per-client disconnect.
- Lock-on-disconnect using the **end4-pC Quickshell lock screen** (on by
  default), plus optional idle inhibition. Connecting never unlocks.
- **Hide screen while a client is connected** (on by default): keeps an
  existing lock screen, otherwise darkens the primary monitor and blocks
  local input while the remote client keeps controlling the compositor.
- Optional wallpaper suppression while a client is connected (desktop image,
  video, centered image and lock wallpaper).
- A full Settings page under **Settings → VNC**.

Not supported:

- A virtual “mirror” output. On Hyprland 0.57 wayvnc cannot capture a mirrored
  headless output; use all monitors or one physical output.
- Audio. VNC carries no audio; use Sunshine/Moonlight or a separate audio
  transport if you need sound.

## Install

Run as the desktop user:

```bash
./optional/vnc/install-user.sh
```

This installs:

- `~/.local/bin/end4pc-vnc`
- `~/.config/systemd/user/wayvnc.service`
- `~/.config/end4-pC/vnc.json`
- `~/.config/end4-pC/vnc.secret` (mode 600)
- `~/.config/end4-pC/vnc/tls/{cert,key}.pem`
- a generated `wayvnc` config under the same directory

It does **not** enable the service by default. Enable it from the VNC Settings
page, or:

```bash
systemctl --user enable --now wayvnc.service
```

The installer generates a random VNC password in
`~/.config/end4-pC/vnc.secret` (mode 600). Set your own password in
**Settings → VNC → Network & Security** before connecting, or read that file
locally and replace it from Settings.

The bind mode is selected in **Settings → VNC → Network & Security**:

| Mode | Addresses | Use |
|---|---|---|
| Automatic (default) | `127.0.0.1`, every physical Ethernet/Wi-Fi IPv4, and the Tailscale IPv4 | Local SSH tunnel, same LAN, and the private tailnet at the same time. |
| Custom | One address you type | A single interface or `0.0.0.0` when you deliberately want all interfaces. |

Examples (replace `<port>` with the port shown in **Settings → VNC**; the
default is `5900`):

```bash
# SSH tunnel from anywhere
ssh -L <port>:127.0.0.1:<port> user@host
# then connect the VNC client to localhost:<port>

# Same Ethernet/Wi-Fi network (double colon = TCP port)
vncviewer <ethernet-ip>::<port>
vncviewer <wifi-ip>::<port>

# Tailscale / VPN
vncviewer <tailscale-ip>::<port>
```

The default is **TLS (VeNCrypt) with a VNC password**. Both clients work:

- **Remmina** (VNC protocol): enter host and port, select the generated CA
  certificate once (or set `cacert` in the connection file), then enter the
  VNC password. libvncclient has no RSA-AES support and its Apple-DH path is
  broken, so Remmina needs TLS. If it reports `Cannot load client certificate
  or key`, generate a throwaway client keypair on the laptop
  (`openssl req -x509 -newkey rsa:2048 -nodes -keyout client.key -out
  client.crt -subj /CN=vnc-client`) and set `clientcert` / `clientkey` in the
  `.remmina` file — the server ignores them, but the library insists on
  loadable files.
- **vncviewer** (TigerVNC 1.13+): accept the one-time certificate fingerprint
  shown in Settings → VNC → Network & Security, then enter the VNC password.

For **vncviewer only**, you can turn off **TLS certificate (X509)** in Settings
→ VNC → Network & Security for certificate-free RSA-AES. Do not use that mode
with Remmina. Never enable Apple-DH ("relax encryption"): neatvnc's
implementation can crash `wayvnc` on an incoming connection.

Set your VNC password with `~/.local/bin/end4pc-vnc password` (reads it from
stdin); the installer creates a random one in `~/.config/end4-pC/vnc.secret`.

X11 viewers need `DISPLAY`. Shells started inside the graphical session
inherit it automatically; if you launch a viewer from a TTY or a script,
source the helper shipped with end4-pC first (it picks the X socket owned
by your user, falling back to `:1`):

```bash
. /path/to/end4-pC/scripts/gui-env.sh
```

## Security

- Authentication is enabled by default. Automatic bind mode refuses to start
  without authentication because it exposes LAN and Tailscale addresses.
- The default is **TLS/VeNCrypt with a VNC password**: the whole session is
  encrypted and both Remmina and vncviewer can connect. Accept the certificate
  fingerprint shown in Settings → VNC → Network & Security on first connect.
- PAM can be enabled to use the system password instead, but it still needs
  the TLS certificate for Remmina.
- Certificate-free mode (TLS switch off) exposes only RSA-AES, which works
  with vncviewer but **not** Remmina. Apple-DH must stay off: neatvnc's
  implementation can crash the server (`__gmpz_powm_sec` divide-by-zero).
- The VNC password is stored in `vnc.secret` with mode `600`. It is never
  printed by `status` and never returned to the Settings page.
- If authentication is disabled, only a loopback bind is allowed.
- **Trusted certificate:** with Tailscale, enable **Tailscale HTTPS certificate**
  in Settings (or run `tailscale cert <magicdns-name>`) to replace the
  self-signed cert with a real Let's Encrypt one — clients connect with no
  fingerprint prompt.
- **Tailscale-only bind:** set bind mode to `tailscale` to expose the port only
  on `tailscale0`; combine with Tailscale ACLs for per-device access control.
- **Brute-force protection:** copy `optional/vnc/files/fail2ban/end4pc-vnc.conf`
  to `/etc/fail2ban/filter.d/` and append the `jail.local` snippet, then
  `systemctl restart fail2ban`.
- **Firewall:** if UFW is enabled, run `sudo ~/.local/bin/end4pc-vnc-firewall
  <port>` to allow loopback, Ethernet/Wi-Fi and Tailscale only. It deliberately
  does not open docker, libvirt, or the hotspot interface.
- **Diagnostics:** `~/.local/bin/end4pc-vnc doctor` checks binaries, config,
  service, port, certificate, tailscale and firewall in one pass.
- The self-signed certificate is intentionally local; compare its SHA256
  fingerprint on first connect.

## Settings page

**Settings → VNC** controls:

- service start/stop/restart and autostart;
- capture mode, output, FPS, cursor, GPU, resizing;
- automatic or custom bind mode, port, authentication, optional TLS certificate, username, password, PAM;
- detected loopback, Ethernet/Wi-Fi and Tailscale addresses with firewall hints;
- remote input and keyboard layout;
- **Lock on disconnect** (on by default, uses the theme lock and never unlocks on connect),
  idle inhibition, exit-on-disconnect, log level;
- **Hide the screen while a client is connected** (on by default);
- **Hide wallpaper while a client is connected** (on by default);
- a **Clients** block with per-session monitoring (user, address, access kind,
  interface, seat, connection time, uptime), per-client **Details** spoilers,
  disconnect, disconnect-all and refresh;
- an **Outputs** block with the monitor description, size, power state and a
  live **Capture now** switch;
- diagnostics, SSH tunnel command and logs.

The page stages VNC changes and sends one JSON patch to the controller. The
controller validates, writes atomically and restarts the user service when
needed. The wallpaper switch is the one exception: it writes the shell setting
`background.vnc.disableWallpaper` directly, like the other theme settings. The
page never restarts Quickshell.

## Adaptive capture resolution

**Settings → VNC → Display → Capture → Adaptive (fit device)** (or
`capture.mode = "adaptive"` in `vnc.json`) captures the selected **Output**
monitor and listens for the VNC client's `SetDesktopSize` request. When a
client (phone, tablet, another computer) asks for its device resolution:

- the selected monitor's Hyprland mode is changed to fit that request while
  preserving aspect ratio and staying within the monitor's largest advertised
  mode;
- WayVNC keeps streaming the captured monitor, so the new framebuffer size is
  sent to the client automatically;
- the original mode, position, scale, transform, mirror state, color
  management, brightness and bit depth are saved in
  `$XDG_RUNTIME_DIR/end4pc-vnc-adaptive.json` before changing anything;
- the original mode is restored when the last client disconnects, or on the
  next controller start if it crashed.

Viewers that only scale locally and never send `SetDesktopSize` (RealVNC
mobile, for example) are handled by **Fallback orientation**
(`capture.adaptiveFallback`, values `portrait` (default), `landscape`, or
`none`). If no size request arrives within two seconds of connecting, the
selected monitor is switched to a 9:20 stream in the configured orientation
sized from its largest mode and restored on disconnect. A viewer that does
send `SetDesktopSize` overrides the fallback immediately and can request
either orientation. RealVNC Viewer mobile does not report its viewport size
to standard VNC servers, so select `portrait` when holding the phone upright
or `landscape` when holding it sideways.

When the adapted monitor is vertical (`height > width`), the shell temporarily
places its bar and dock vertically on the left for the duration of the
adapted session; both return to the configured top/bottom layout when the
monitor is landscape again. These are runtime-only overrides, never written
to the user configuration.

Client-driven resizing is always enabled in adaptive mode; the “Disable
client-driven resizing” switch applies to Single/All modes only. Adaptive mode
uses `wayvnc -o <output>` (one source monitor), not desktop `-a` capture.

## Hide screen while a client is connected

With **Settings → VNC → Behaviour → Hide the screen while a client is
connected** enabled (default), connecting a client hides the physical screen
without touching what wayvnc captures:

- If the session is already **locked**, the lock screen is held as-is.
- Otherwise **every connected physical monitor** is blacked out while the
  compositor keeps rendering normally, so the remote VNC stream stays visible
  and controllable:
  - panels with a sysfs backlight (the internal eDP/LVDS panel) get brightness 0;
  - monitors without one (external HDMI/DisplayPort) get a zero DRM gamma LUT
    from the tiny `end4pc-vnc-gamma` helper. The LUT is applied at scanout,
    after the compositor buffer, so WayVNC captures the normal image while the
    physical panel shows nothing. Compositor DPMS is only a last-resort
    fallback when the helper is unavailable.
- Local keyboards, mice, touchpads and tablets are disabled through
  `hl.device(...)` and also grabbed exclusively at the evdev level, so local
  input stops while wayvnc's virtual keyboard/pointer keep working. Grabs are
  released automatically if the controller crashes.
- On the last disconnect the original brightness is restored, gamma helpers
  exit (resetting the LUT) and local input is re-enabled before an optional
  lock-on-disconnect. The pending privacy state is stored in
  `$XDG_RUNTIME_DIR/end4pc-vnc-privacy.json` and recovered on the next start
  if the controller crashes. While the panel is hidden, the shell's brightness
  readback pauses so it cannot overwrite the saved level with the temporary
  zero.
- Screens without hardware brightness use a software dim layer. That layer is
  skipped while a VNC client is connected, so it is not baked into the remote
  stream; the local brightness level comes back on disconnect.

## Wallpaper suppression

With **Settings → VNC → Behaviour → Hide wallpaper while a client is connected**
enabled (default), the desktop falls back to a solid theme color for as long as
at least one VNC client is connected: the image layer is cleared, the video is
paused, and the centered and lock-screen wallpapers are hidden too. Everything
is restored when the last client disconnects. A manual pause or the battery
pause policy is kept separate, so neither canceling the other.

The controller watches `wayvncctl event-receive` and publishes connection state
on change to `$XDG_RUNTIME_DIR/end4pc-vnc-clients.json`. The shell reads that
small file instead of polling the full status command. Diagnostics:

```bash
cat "$XDG_RUNTIME_DIR/end4pc-vnc-clients.json"
qs -c end4-pC ipc call vnc status
qs -c end4-pC ipc call livewallpaper status
```

## Interactive configurator over SSH

The same controller has a text menu built for SSH:

```bash
ssh -t user@host
vnc-configurator
# or
end4pc-vnc menu
```

It covers the service, bind mode, port, authentication/TLS certificate/PAM/password, capture, encoding,
input, behaviour, clients, live output switching and logs. Changes are staged;
the menu applies them through the same validated controller as the Settings
page. It needs a TTY (`ssh -t`) for prompts and password entry.

## CLI

```bash
~/.local/bin/end4pc-vnc status
~/.local/bin/end4pc-vnc apply --stdin < settings.json
~/.local/bin/end4pc-vnc service start|stop|restart
~/.local/bin/end4pc-vnc service autostart-on|autostart-off
~/.local/bin/end4pc-vnc password          # reads the password from stdin
~/.local/bin/end4pc-vnc cert regenerate
~/.local/bin/end4pc-vnc clients          # user, address, access kind, seat, uptime
~/.local/bin/end4pc-vnc outputs          # name, description, size, power, capture
~/.local/bin/end4pc-vnc disconnect <id>
~/.local/bin/end4pc-vnc disconnect-all
~/.local/bin/end4pc-vnc output-set HDMI-A-2
~/.local/bin/end4pc-vnc desktop-name "end4-pC"
~/.local/bin/end4pc-vnc doctor
~/.local/bin/end4pc-vnc log -n 200
~/.local/bin/end4pc-vnc menu        # interactive configurator
```

The QML singleton also exposes `qs -c end4-pC ipc call vnc refresh` and
`... ipc call vnc applyCurrent` for diagnostics.

## Uninstall

```bash
./optional/vnc/uninstall-user.sh          # keeps config/TLS/password
./optional/vnc/uninstall-user.sh --purge  # removes config/TLS/password too
```

## Legacy installer

`install-vnc.sh` is the old full/hidden VKMS setup. It is **retired** and exits
unless `END4PC_VNC_LEGACY=1` is set. It created a second Hyprland session and
was the source of the earlier audio/config/lock problems. The old documentation
is preserved as `README-legacy.md`; do not use it for new installs.

## Troubleshooting

- `systemctl --user status wayvnc.service`
- `journalctl --user -u wayvnc.service -n 200 --no-pager`
- `~/.local/bin/end4pc-vnc validate`
- `ss -ltnp | grep 5900` (or your configured port)
- If the input is view-only, check **Allow remote input** and that the
  compositor accepted virtual keyboard/pointer devices.
- If the screen is locked and the remote is black, the compositor may block
  screen capture during `ext-session-lock`; unlock locally or use a separate
  capture stack.
