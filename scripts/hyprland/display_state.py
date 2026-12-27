#!/usr/bin/env python3
"""Persist the user's primary monitor selection.

Hyprland has no ``primary`` field on a monitor rule: it treats the first
monitor rule in the configuration as the primary output.  This helper keeps
the selection in ``~/.config/end4-pC/displays.json`` and moves the matching
``hl.monitor(...)`` block to the top of ``~/.config/hypr/monitors.lua`` so the
choice survives the next compositor start.  The shell applies the runtime
cursor default separately through ``cursor:default_monitor``.

Usage:
    display_state.py --get
    display_state.py --set-primary eDP-1
    display_state.py --clear-primary
    display_state.py --get --file /tmp/monitors.lua
"""

from __future__ import annotations

import argparse
import json
import os
import re
import tempfile
from pathlib import Path

DEFAULT = {"primary": ""}
NAME_RE = re.compile(r"^[A-Za-z0-9_.:-]+$")


def state_path() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(
        os.environ.get("HOME") or str(Path.home()), ".config"
    )
    return Path(base) / "end4-pC" / "displays.json"


def monitors_path() -> Path:
    home = os.environ.get("HOME") or str(Path.home())
    return Path(home) / ".config" / "hypr" / "monitors.lua"


def read_state(path: Path | None = None) -> dict:
    file_path = path or state_path()
    try:
        data = json.loads(file_path.read_text(encoding="utf-8") or "{}")
    except (OSError, ValueError):
        return dict(DEFAULT)
    if not isinstance(data, dict):
        return dict(DEFAULT)
    primary = data.get("primary", "")
    if not isinstance(primary, str) or (primary and not NAME_RE.match(primary)):
        primary = ""
    return {"primary": primary}


def write_state(primary: str, path: Path | None = None) -> dict:
    primary = (primary or "").strip()
    if primary and not NAME_RE.match(primary):
        raise ValueError(f"invalid monitor name: {primary!r}")
    file_path = path or state_path()
    data = {"primary": primary}
    file_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{file_path.name}.", dir=str(file_path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(data, handle, indent=2, sort_keys=True)
            handle.write("\n")
        os.replace(tmp_name, file_path)
    finally:
        if os.path.exists(tmp_name):
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
    return data


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--get", action="store_true", help="print the saved state as JSON")
    parser.add_argument("--set-primary", metavar="OUTPUT", help="save OUTPUT as the primary monitor")
    parser.add_argument("--clear-primary", action="store_true", help="clear the primary monitor")
    parser.add_argument("--file", type=Path, help="monitors.lua path (defaults to ~/.config/hypr/monitors.lua)")
    parser.add_argument("--state-file", type=Path, help="displays.json path (defaults to ~/.config/end4-pC/displays.json)")
    args = parser.parse_args(argv)

    if args.set_primary is not None:
        try:
            data = write_state(args.set_primary, args.state_file)
        except ValueError as exc:
            parser.error(str(exc))
        reordered = False
        try:
            import monitor_configurator
            target = args.file or monitors_path()
            reordered = monitor_configurator.reorder_block_first(str(target), args.set_primary)
        except Exception:
            reordered = False
        print(json.dumps({**data, "reordered": reordered}, sort_keys=True))
        return 0
    if args.clear_primary:
        data = write_state("", args.state_file)
        print(json.dumps(data, sort_keys=True))
        return 0
    print(json.dumps(read_state(args.state_file), sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
