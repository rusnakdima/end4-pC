#!/usr/bin/env python3
"""Generate fzf options from the end4-pC Material 3 palette.

The shell keeps the current wallpaper's Material 3 tokens in
``${XDG_STATE_HOME:-~/.local/state}/quickshell/user/generated/colors.json``.
This script turns those tokens into a one-line option string used by the fish
Ctrl+R / Ctrl+T / Alt+C widgets, so the picker follows the wallpaper like the
rest of the theme.

Usage:
    fzf-theme.py [OUTPUT] [PALETTE]

    OUTPUT   path of the option file to write
    PALETTE  path of the Material 3 token file

On a missing or unparsable palette the script exits 0 without writing: the
previous theme stays in place instead of the picker losing its colours.
"""

from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path

STATE_DIR = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "quickshell" / "user" / "generated"
DEFAULT_OUTPUT = STATE_DIR / "fzf-theme.opts"
DEFAULT_PALETTE = STATE_DIR / "colors.json"

# fzf role -> Material 3 tokens, first available token wins.
ROLES = {
    "bg": ("surface", "surface_container", "#1b1b1f"),
    "fg": ("on_surface", "surface", "#e3e1e5"),
    "list-fg": ("on_surface", "surface", "#e3e1e5"),
    "bg+": ("primary_container", "surface_container_high", "#31303e"),
    "fg+": ("on_primary_container", "on_surface", "#c9c2ff"),
    "hl": ("primary", "on_surface", "#c9c2ff"),
    "hl+": ("primary", "on_surface", "#c9c2ff"),
    "pointer": ("primary", "on_surface", "#c9c2ff"),
    "prompt": ("primary", "on_surface", "#c9c2ff"),
    "spinner": ("primary", "on_surface", "#c9c2ff"),
    "query": ("primary", "on_surface", "#c9c2ff"),
    "border": ("outline_variant", "outline", "#77737e"),
    "preview-border": ("outline_variant", "outline", "#77737e"),
    "separator": ("outline_variant", "outline", "#77737e"),
    "scrollbar": ("outline_variant", "outline", "#77737e"),
    "preview-bg": ("surface_container_low", "surface_container", "#26252d"),
    "header-bg": ("surface_container_low", "surface_container", "#26252d"),
    "header": ("on_surface_variant", "on_surface", "#c7c4cf"),
    "info": ("on_surface_variant", "on_surface", "#c7c4cf"),
    "marker": ("secondary", "primary", "#b4b4c0"),
}

LAYOUT = ("--border", "rounded", "--height", "55%", "--layout", "reverse",
          "--padding", "1,2", "--margin", "3%", "--info", "inline")


def normalize(value: object) -> str:
    """Return a #rrggbb string for a Material 3 token value."""
    if not isinstance(value, str):
        return ""
    value = value.strip()
    if not value:
        return ""
    if not value.startswith("#"):
        value = "#" + value
    if len(value) == 4:
        value = "#" + "".join(ch * 2 for ch in value[1:])
    if len(value) != 7:
        return ""
    try:
        int(value[1:], 16)
    except ValueError:
        return ""
    return value.lower()


def load_palette(path: str | os.PathLike[str]) -> dict[str, str]:
    try:
        with open(path, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict):
        return {}
    tokens = {}
    for name, value in data.items():
        color = normalize(value)
        if color:
            tokens[name] = color
    return tokens


def color(tokens: dict[str, str], role: str) -> str:
    """Resolve an fzf colour role from the palette, with a dark fallback."""
    for candidate in ROLES[role]:
        if candidate.startswith("#"):
            return candidate
        if candidate in tokens:
            return tokens[candidate]
    return "#ffffff"


def build_options(tokens: dict[str, str]) -> str:
    """Build one line of fzf options. Never adds --preview: fzf owns it."""
    colors = ",".join(f"{role}:{color(tokens, role)}" for role in ROLES)
    return " ".join(("--color=" + colors, *LAYOUT))


def write_options(options: str, path: str | os.PathLike[str]) -> bool:
    """Atomically replace the option file with a single line."""
    target = Path(path)
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(prefix=".fzf-theme-", dir=target.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                handle.write(options.strip() + "\n")
            os.chmod(tmp, 0o644)
            os.replace(tmp, target)
        except BaseException:
            try:
                os.unlink(tmp)
            except FileNotFoundError:
                pass
            raise
    except OSError:
        return False
    return True


def main(argv: list[str] | None = None) -> int:
    args = list(sys.argv[1:] if argv is None else argv)
    output = args[0] if len(args) > 0 else str(DEFAULT_OUTPUT)
    palette = args[1] if len(args) > 1 else str(DEFAULT_PALETTE)
    tokens = load_palette(palette)
    if not tokens:
        return 0
    return 0 if write_options(build_options(tokens), output) else 1


if __name__ == "__main__":
    raise SystemExit(main())
