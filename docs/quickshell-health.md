# Quickshell session health — runbook

## Incident (2026-12-11): shell alive, Hyprland tracking dead

Symptoms: both monitors showed workspace 1, the launcher showed no
workspace content, Alt+Tab (window switcher) did nothing, and the
voice assistant appeared stuck on "Listening…".

Root cause: Quickshell instances relaunched manually from a terminal
(`kill` + `qs …`) lacked `HYPRLAND_INSTANCE_SIGNATURE` in their
environment. Without it the shell cannot talk to Hyprland's socket, so
workspace/focus tracking silently falls back to defaults while the
shell looks alive. Log line: `[session]
HYPRLAND_INSTANCE_SIGNATURE= has no live .socket.sock`.

Contributing cause: repeated manual instance kills instead of the
theme reload path (`scripts/hyprland/reload-shell.sh`), which reloads
through IPC without killing the shell, and orphaned STT backends from
dead instances competing for CPU.

## Prevention (now in place)

- Autostart and any manual start go through
  `scripts/quickshell-launch.sh`, which rediscovers the live signature
  from `/run/user/$UID/hypr/*/.socket.sock` on every launch and refuses
  to mistake a wrong-env instance for a healthy one.
- `scripts/health-check.sh` verifies: exactly one instance, signature
  env matches the live socket, IPC answers, key globals
  (`windowSwitcherNext`, `voiceAssistantToggle`) registered, monitors
  report distinct active workspaces, instance log clean.
- `systemd/user/end4pc-shell-health.timer` runs the health check in
  report-only mode every 15 minutes. It never restarts the shell on its
  own: an automatic restart replaced the whole shell and looked like a
  surprise theme reload. `--fix` (guarded: never while locked, at most
  once per 30 minutes) and `quickshell-launch.sh --restart` stay
  available for manual healing.

## When something looks wrong

```sh
~/.config/quickshell/end4-pC/scripts/health-check.sh          # diagnose
~/.config/quickshell/end4-pC/scripts/health-check.sh --fix    # heal (guarded)
~/.config/quickshell/end4-pC/scripts/quickshell-launch.sh --restart
```

Theme reloads after sync: use `scripts/hyprland/reload-shell.sh`
(never kill the shell — the lock surface lives in it).

Manual quickshell launches from a terminal must always go through
`quickshell-launch.sh`, never bare `qs -n -p …`.
