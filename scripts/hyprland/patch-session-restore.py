#!/usr/bin/env python3
"""Start hypr-persist from Hyprland's execs.lua, once per Hyprland start.

A top-level ``hl.exec_cmd`` runs on every Hyprland config reload. That would
spawn a second hypr-persist daemon every time sync.sh or a settings change
runs ``hyprctl reload``, and each daemon can restore the saved session again.
The daemon therefore belongs inside ``hl.on("hyprland.start", ...)``.

end4-pC owns the managed block below; the upstream Hyprland config is the
user's. An active custom invocation (for example one with ``--config``) is
left untouched so a user-tuned command survives reinstalls.
"""

import argparse
import re
from pathlib import Path

START = "-- >>> end4-pC session restore"
END = "-- <<< end4-pC session restore"
COMMENT = "-- end4-pC: session restore — reopen the last workspace layout on login."
DAEMON_LINE = ('hl.exec_cmd("bash " .. HOME .. '
               '"/.config/quickshell/end4-pC/scripts/hypr-session-restore/'
               'sessionctl.sh start-daemon")')

# Take the restore idle inhibitor before the daemon starts spawning windows,
# so an idle lock (however short its timeout) cannot fire mid-restore.
# sessionctl's reconcile/restore releases it when placement is done.
INHIBIT_LINE = ('hl.exec_cmd("bash " .. HOME .. '
                '"/.config/quickshell/end4-pC/scripts/hypr-session-restore/'
                'sessionctl.sh inhibit-start")')

# Run as a plain detached command, not via hl.timer: Hyprland 0.57 drops
# Lua timers on every config reload, and a reload (theme settings, keybind
# overrides) during the first seconds after login silently cancelled the
# login reconcile, leaving zen/kitty un-restored. A spawned shell survives
# reloads.
RECONCILE_LINE = ('hl.exec_cmd("sleep 4 && bash " .. HOME .. '
                  '"/.config/quickshell/end4-pC/scripts/hypr-session-restore/'
                  'sessionctl.sh reconcile")')

MANAGED_BLOCK = "\n".join((
    START,
    COMMENT,
    'hl.on("hyprland.start", function()',
    "    " + INHIBIT_LINE,
    "    " + DAEMON_LINE,
    "    " + RECONCILE_LINE,
    "end)",
    END,
    "",
))

# The exact line the old installer added, with or without the comment marker.
LEGACY_ACTIVE = re.compile(
    r'^\s*hl\.exec_cmd\s*\(\s*["\']hypr-persist["\']\s*\)\s*$'
)
LEGACY_COMMENTED = re.compile(
    r'^\s*--\s*hl\.exec_cmd\s*\(\s*["\']hypr-persist["\']\s*\)\s*$'
)
# Any other active hypr-persist invocation. It may carry user arguments.
CUSTOM_ACTIVE = re.compile(
    r'^\s*hl\.exec_cmd\s*\(.*hypr-persist.*\)'
)


def has_managed_block(text: str) -> bool:
    """True when our start-handler block is already present."""
    if START not in text or END not in text:
        return False
    block = text[text.index(START):text.index(END)]
    return ("hyprland.start" in block and DAEMON_LINE in block
            and INHIBIT_LINE in block and RECONCILE_LINE in block)


def patch(text: str) -> tuple[str, int]:
    """Return (new text, number of lines changed)."""
    if has_managed_block(text):
        return text, 0

    # Remove an older managed block (without the login reconcile) before
    # appending the current one, so an upgrade never leaves two handlers.
    source_text = text
    if START in source_text and END in source_text:
        before = source_text[:source_text.index(START)]
        after = source_text[source_text.index(END) + len(END):]
        source_text = before + after.lstrip("\n")

    out: list[str] = []
    removed_legacy = False
    custom_active = False

    for line in source_text.splitlines(keepends=True):
        stripped = line.strip()
        if stripped == COMMENT:
            removed_legacy = True
            continue
        if LEGACY_ACTIVE.match(line) or LEGACY_COMMENTED.match(line):
            removed_legacy = True
            continue
        if CUSTOM_ACTIVE.match(line):
            custom_active = True
        out.append(line)

    # A custom invocation (with arguments) is the user's. Remove an old
    # end4-pC line if one is also present, but never add a second daemon.
    if custom_active:
        if not removed_legacy:
            return text, 0
        return "".join(out), 1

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
        print("[install] session restore: added hypr-persist to the Hyprland start handler")
    else:
        print("[install] session restore: hypr-persist autostart already configured")


if __name__ == "__main__":
    main()
