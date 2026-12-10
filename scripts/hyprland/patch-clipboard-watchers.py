#!/usr/bin/env python3
"""Enable the cliphist clipboard watchers in Hyprland's execs.lua.

The clipboard history UI in end4-pC (services/Cliphist.qml) only mirrors
`cliphist list`. Older configs shipped the watcher lines commented out with
the note "ii QS not running, Ambxst uses its own clipboard", which is stale:
end4-pC is the active Quickshell config. This script re-enables the text and
image watchers, which store each copy in cliphist and refresh the shell over
IPC. It is idempotent and keeps the plain watcher disabled to avoid duplicate
store calls.

There is deliberately no video watcher: cliphist stores non-image binary
data as raw text, so an MP4 entry would corrupt its line-based list.
Recordings instead store their file URI as a text entry (see
scripts/videos/record.sh), which the clipboard UI previews as video.
"""

import argparse
import re
from pathlib import Path

WATCHERS = {
    "text": "hl.exec_cmd(\"wl-paste --type text --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'\")",
    "image": "hl.exec_cmd(\"wl-paste --type image --watch bash -c 'cliphist store && qs -c $qsConfig ipc call cliphistService update'\")",
}
STALE_COMMENT = re.compile(r"^(\s*)--\s*Clipboard: history.*disabled.*$")
NEW_COMMENT = "-- Clipboard: history — store copies in cliphist and refresh the end4-pC UI."


def patch(text: str) -> tuple[str, int]:
    """Return (new text, number of lines rewritten)."""
    out: list[str] = []
    changes = 0

    for line in text.splitlines(keepends=True):
        newline = "\r\n" if line.endswith("\r\n") else ("\n" if line.endswith("\n") else "")
        content = line[: -len(newline)] if newline else line
        stripped = content.strip()
        indent = content[: len(content) - len(content.lstrip())]
        body = stripped[2:].lstrip() if stripped.startswith("--") else stripped

        if "hl.exec_cmd" in body and "wl-paste" in body and "cliphist store" in body:
            kind = "text" if "--type text" in body else ("image" if "--type image" in body else None)
            if kind and stripped.startswith("--"):
                out.append(indent + WATCHERS[kind] + newline)
                changes += 1
            else:
                # Already active, or the plain watcher (kept off on purpose).
                out.append(line)
            continue

        if STALE_COMMENT.match(content):
            out.append(indent + NEW_COMMENT + newline)
            changes += 1
            continue

        out.append(line)

    return "".join(out), changes


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", required=True, type=Path, help="hyprland/execs.lua to patch")
    args = parser.parse_args()

    original = args.file.read_text()
    patched, count = patch(original)
    if count:
        args.file.write_text(patched)
        print(f"[install] clipboard: enabled cliphist watchers ({count} line(s))")
    else:
        print("[install] clipboard: cliphist watchers already enabled")


if __name__ == "__main__":
    main()
