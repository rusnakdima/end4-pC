#!/usr/bin/env python3
"""Start hypr-persist from Hyprland's execs.lua, exactly once.

end4-pC owns the autostart fragment but the upstream Hyprland config is the
user's: this patch is additive and idempotent. A commented-out or missing
daemon line is enabled; an active line (including one with custom arguments)
is left alone so a user-tuned invocation survives reinstalls.
"""

import argparse
import re
from pathlib import Path

LINE = 'hl.exec_cmd("hypr-persist")'
COMMENT = "-- end4-pC: session restore — reopen the last workspace layout on login."
EXEC_LINE = re.compile(r"^\s*(?:--\s*)?hl\.exec_cmd\s*\(")


def patch(text: str) -> tuple[str, int]:
    """Return (new text, number of lines changed)."""
    out: list[str] = []
    active = False
    changes = 0

    for line in text.splitlines(keepends=True):
        newline = "\r\n" if line.endswith("\r\n") else ("\n" if line.endswith("\n") else "")
        content = line[: -len(newline)] if newline else line
        indent = content[: len(content) - len(content.lstrip())]

        if "hypr-persist" in content and EXEC_LINE.match(content):
            active = True
            if content.lstrip().startswith("--"):
                out.append(indent + LINE + newline)
                changes += 1
            else:
                out.append(line)
            continue

        out.append(line)

    if not active:
        if out and not out[-1].endswith("\n"):
            out[-1] = out[-1] + "\n"
        out.append(COMMENT + "\n" + LINE + "\n")
        changes += 1

    return "".join(out), changes


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", required=True, type=Path, help="hyprland/execs.lua to patch")
    args = parser.parse_args()

    original = args.file.read_text()
    patched, count = patch(original)
    if count:
        args.file.write_text(patched)
        print("[install] session restore: added hypr-persist autostart")
    else:
        print("[install] session restore: hypr-persist autostart already configured")


if __name__ == "__main__":
    main()
