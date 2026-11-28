#!/usr/bin/env python3
"""Map DRM connector names to sysfs backlight device names.

Each ``/sys/class/backlight/<device>/device`` symlink points at a DRM
connector directory such as ``card1-eDP-1``. Stripping the ``cardN-`` prefix
yields the connector name that Quickshell/Hyprland use for a screen (and that
``Brightness.qml`` already uses to match ddcutil output), so a screen's
internal backlight can be addressed with ``brightnessctl -d <device>``.

Output is one ``connector device`` line per backlight, sorted, for easy
parsing by Quickshell's SplitParser.
"""

import os
from pathlib import Path

BACKLIGHT_ROOT = "/sys/class/backlight"


def discover(root=BACKLIGHT_ROOT):
    """Return a {connector: backlight device name} mapping."""
    root = Path(root)
    mapping = {}
    if not root.is_dir():
        return mapping
    for dev in sorted(root.iterdir()):
        link = dev / "device"
        if not link.exists():
            continue
        target = os.path.basename(os.path.realpath(link))
        if not target.startswith("card") or "-" not in target:
            continue
        connector = target.split("-", 1)[1]
        if connector:
            mapping[connector] = dev.name
    return mapping


def format_mapping(mapping):
    """Render the mapping as sorted ``connector device`` lines."""
    return "".join(f"{connector} {device}\n"
                   for connector, device in sorted(mapping.items()))


if __name__ == "__main__":
    print(format_mapping(discover()), end="")
