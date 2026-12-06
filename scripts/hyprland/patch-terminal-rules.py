#!/usr/bin/env python3
"""Keep new terminal windows tiled instead of inheriting fullscreen.

Hyprland gives a newly spawned window the fullscreen state of the focused
window. When a maximized app launches the terminal (for example SUPER+T),
kitty opens maximized over the rest of the desktop. A static window rule
forces it to tile on creation; SUPER+D still maximizes it afterwards.

The live ~/.config/hypr/hyprland/rules.lua is owned by the upstream dots, so
the rule is appended as a small managed block. Re-running the deploy is a
no-op, and user rules elsewhere in the file are left untouched.
"""

import argparse
from pathlib import Path

START = "-- >>> end4-pC terminal window rules (managed)"
END = "-- <<< end4-pC terminal window rules"
RULE = (
    'hl.window_rule({ match = { class = "^kitty$" }, '
    'tile = true, fullscreen = false, fullscreen_state = "0" })'
)

MANAGED_BLOCK = "\n".join(("", START, RULE, END, ""))


def patch(text: str) -> tuple[str, int]:
    """Return (new text, number of blocks added)."""
    if START in text or RULE in text:
        return text, 0

    result = text
    if result and not result.endswith("\n"):
        result += "\n"
    return result + MANAGED_BLOCK, 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", required=True, type=Path, help="hyprland/rules.lua to patch")
    args = parser.parse_args()

    original = args.file.read_text()
    patched, count = patch(original)
    if count:
        args.file.write_text(patched)
        print("[terminal-rules] terminals now open tiled; SUPER+D still maximizes")
    else:
        print("[terminal-rules] terminal window rule already configured")


if __name__ == "__main__":
    main()
