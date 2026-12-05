#!/usr/bin/env python3
"""Load the generated session workspace→monitor bindings in Hyprland.

end4-pC owns the managed block below; the upstream `hyprland.lua` is the
user's file. The generated Lua file is optional: it exists only after the
shell has saved a session, so the require is guarded by `is_file_exists`.
"""

import argparse
from pathlib import Path

START = "-- >>> end4-pC session workspaces"
END = "-- <<< end4-pC session workspaces"
COMMENT = "-- end4-pC: workspace/monitor bindings from the last saved session"
REQUIRE = 'require("hyprland/shellOverrides/sessionWorkspaces")'
GUARD = ('if is_file_exists(HOME .. '
         '"/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua") then')

MANAGED_BLOCK = "\n".join((
    START,
    COMMENT,
    GUARD,
    "    " + REQUIRE,
    "end",
    END,
    "",
))


def has_managed_block(text: str) -> bool:
    if START not in text or END not in text:
        return False
    block = text[text.index(START):text.index(END)]
    return "sessionWorkspaces" in block and REQUIRE in block


def patch(text: str) -> tuple[str, int]:
    """Return (new text, number of lines changed)."""
    if has_managed_block(text):
        return text, 0
    result = text
    if result and not result.endswith("\n"):
        result += "\n"
    if result.strip():
        result += "\n"
    result += MANAGED_BLOCK
    return result, 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", required=True, type=Path, help="hyprland.lua to patch")
    args = parser.parse_args()
    original = args.file.read_text()
    patched, count = patch(original)
    if count:
        args.file.write_text(patched)
        print("[session-restore] added generated workspace bindings to hyprland.lua")
    else:
        print("[session-restore] workspace binding require already configured")


if __name__ == "__main__":
    main()
