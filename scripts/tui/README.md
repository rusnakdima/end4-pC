# end4-pC control TUI

`scripts/tui/end4pc-ctl` is a dependency-free Python text UI for the services
the theme owns. It works in a normal terminal and over `ssh -t`.

Installed by `install.sh` as `~/.local/bin/end4pc-ctl`, with fish short
commands from `dots/.config/fish/conf.d/end4pc-tui.fish`:

| Command | Opens |
| --- | --- |
| `end4pc` | main menu |
| `vnc` | VNC service, clients, doctor, log, full configurator |
| `wifi` | Wi-Fi status, scan, connect, disconnect, forget |
| `bt` | Bluetooth power, scan, pair, connect, trust, remove |
| `ap` | AIC hotspot menu: status, start, stop, edit, leases |
| `ap-start` | start AP using the saved config (no prompts) |
| `ap-stop` | stop AP |
| `ap-status` | AP status only |
| `ap-edit` | edit saved AP SSID / passphrase / channel, without starting it |
| `end4pc-sys` | addresses, shell reload, git status, installer |
| `end4pc-status` | one-line status of all four services |
| `end4pc-help` | list every command and shortcut (`end4pc-ctl help`) |
| `end4pc-sync` | fast-sync AI/task changes into the live config (~0.3s) |
| `end4pc-sync-check` | dry run of fast sync |
| `end4pc-sync-reload` | fast sync + shell reload |
| `end4pc-speed` | measure script execution time (`end4pc-ctl speed`) |

You can also call the launcher directly with a section name:

```sh
end4pc-ctl vnc
end4pc-ctl wifi
end4pc-ctl bt
end4pc-ctl ap
end4pc-ctl sys
end4pc-ctl status
```

Backends used (all already part of the project or the system):

- VNC: `optional/vnc/bin/end4pc-vnc` (or the installed `~/.local/bin/end4pc-vnc`)
- Wi-Fi: `nmcli`, falling back to `iwctl`
- Bluetooth: `bluetoothctl` plus `scripts/bluetooth/bluez-state.py`
- AP: `scripts/hotspot/aic-hotspot` via `sudo` for start/stop. `ap-start`
  reuses the SSID, passphrase and channel from the theme's config at
  `~/.config/illogical-impulse/config.json` → `hotspot`; `ap-edit` changes
  only that block and leaves the shell running.

The launcher is a symlink into this repo, so it resolves its helper scripts
relative to the project regardless of the current directory.

### Fast sync for AI/task changes
`end4pc-fast-sync` copies only files whose bytes actually differ, without the
~7s hash-cache/manifest/verification work in `sync.sh`. The checkout is
authoritative by default, so changes made by an AI task reach the live tree
even when `sync.sh` previously misclassified them as user edits. Use
`--guard-user` to preserve saved edits, `--reload` to reload the shell, and
`--dry-run` to preview. Install-patched scripts are left intact; deletions
need a full `./sync.sh`.
