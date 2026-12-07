#!/usr/bin/env python3
"""Refresh the systemd user environment from Hyprland's live session.

Hyprland's environment is correct for its children, but the systemd --user
manager keeps the values imported by the first login and never learns the
live Xwayland/Wayland display of a later session. A shell started through
systemd then inherits a stale DISPLAY, and X11 applications launched from the
theme (Steam is one) fail with "Unable to open X11 display".

The deployed execs.lua used to export only WAYLAND_DISPLAY and
XDG_CURRENT_DESKTOP with `dbus-update-activation-environment --systemd`.
Replace that partial command with a call to sync-session-env.sh, which
resolves the live values and updates both D-Bus and systemd. Existing installs
get the same managed command; a config without the old line gets a managed
`hyprland.start` block instead.
"""

import argparse
import re
from pathlib import Path

START = "-- >>> end4-pC session environment (managed)"
END = "-- <<< end4-pC session environment"
SYNC = "$HOME/.config/quickshell/end4-pC/scripts/hyprland/sync-session-env.sh"
LAUNCH_SCRIPT = "$HOME/.config/quickshell/end4-pC/scripts/launch-shell.sh"
COMMAND = f'hl.exec_cmd("sleep 1 && {SYNC}")'

# The shell is started before the environment refresh above runs, so it can
# inherit an empty DISPLAY and no XAUTHORITY. Start it through launch-shell.sh,
# which sources gui-env.sh first, so every app the shell launches gets a live
# X11/Wayland environment regardless of when the systemd refresh happens.
QS_LAUNCH = re.compile(r'(hl\.exec_cmd\(")qs (-c \$qsConfig[^"]*)("\))')
QS_LAUNCH_PREFIX = f"bash {LAUNCH_SCRIPT} "

MANAGED_BLOCK = "\n".join((
    START,
    'hl.on("hyprland.start", function()',
    "    " + COMMAND,
    "end)",
    END,
    "",
))

# The upstream line. Keep the surrounding hl.exec_cmd(...) and any trailing
# comment; only the command string is end4-pC's to manage.
DBUS_CALL = re.compile(
    r'(hl\.exec_cmd\(")[^"]*dbus-update-activation-environment[^"]*--systemd[^"]*("\))'
)
REPLACEMENT = r'\1sleep 1 && ' + SYNC + r'\2'


def patch(text: str) -> tuple[str, int]:
    """Return (new text, number of lines changed)."""
    # Once the old dbus line is replaced and the shell launch is wrapped,
    # there is nothing left to do. A text that only has the sync line (older
    # installs) still needs its shell launch wrapped.
    if SYNC in text and not QS_LAUNCH.search(text):
        return text, 0

    out: list[str] = []
    changed = 0
    for line in text.splitlines(keepends=True):
        newline = "\r\n" if line.endswith("\r\n") else ("\n" if line.endswith("\n") else "")
        content = line[: -len(newline)] if newline else line
        new_content, count = DBUS_CALL.subn(REPLACEMENT, content)
        changed += count
        # Wrap the shell launch itself: the sync command below it runs too
        # late for a shell that is already running.
        if QS_LAUNCH_PREFIX not in new_content:
            new_content, count = QS_LAUNCH.subn(
                lambda m: m.group(1) + QS_LAUNCH_PREFIX + m.group(2) + m.group(3),
                new_content,
            )
            changed += count
        out.append(new_content + newline)

    if changed:
        return "".join(out), changed

    result = "".join(out)
    if result and not result.endswith("\n"):
        result += "\n"
    if result.strip():
        result += "\n"
    result += MANAGED_BLOCK
    return result, 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", required=True, type=Path, help="hyprland/execs.lua to patch")
    args = parser.parse_args()

    original = args.file.read_text()
    patched, count = patch(original)
    if count:
        args.file.write_text(patched)
        print("[install] session env: wired the systemd display refresh into the Hyprland start")
    else:
        print("[install] session env: systemd display refresh already configured")


if __name__ == "__main__":
    main()
