#!/usr/bin/env python3
"""Let the player restore PiP dimensions instead of forcing monitor proportions."""

import os
import sys
import tempfile
from pathlib import Path

# Match only the stock rule. Keep custom sizes, pinning and placement intact.
STOCK_SIZE = rb'hl.window_rule({ match = { title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, size = { "(monitor_w*0.25)", "(monitor_h*0.25)" } })'


def patch(path: Path) -> None:
    path = path.resolve()
    if not path.is_file():
        return
    original = path.read_bytes()
    updated = b"".join(line for line in original.splitlines(keepends=True)
                       if line.strip() != STOCK_SIZE)
    if original == updated:
        return

    # Hyprland watches this file. Publish the complete edit in one rename.
    info = path.stat()
    with tempfile.TemporaryDirectory(dir=path.parent) as directory:
        tmp = Path(directory) / path.name
        tmp.write_bytes(updated)
        if os.geteuid() == 0:
            os.chown(tmp, info.st_uid, info.st_gid)
        tmp.chmod(info.st_mode & 0o777)
        tmp.replace(path)
    print(f"Removed the stock PiP size override from {path}")


if __name__ == "__main__":
    patch(Path(sys.argv[1]))
