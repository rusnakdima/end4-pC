#!/usr/bin/env python3
"""Pure helpers for remembering and restoring a Hyprland window layout.

hypr-persist owns the session TOML. This module only reads it to generate
workspace→monitor bindings and to find windows that did not come back after a
restore. No Hyprland connection is opened here; callers supply the JSON they
get from `hyprctl`.
"""

import argparse
import collections
import json
import tomllib
from pathlib import Path

START = "-- >>> end4-pC session workspaces"
END = "-- <<< end4-pC session workspaces"


def read_windows(path: Path) -> list[dict[str, str]]:
    """Return the `[[window]]` entries of a hypr-persist session file."""
    with open(path, "rb") as fh:
        data = tomllib.load(fh)
    windows = []
    for raw in data.get("window", []):
        windows.append({
            "app_id": str(raw.get("app_id", "")),
            "launch_cmd": str(raw.get("launch_cmd", "")),
            "workspace": str(raw.get("workspace", "")),
            "monitor": str(raw.get("monitor", "")),
        })
    return windows


def _workspace_key(value: str):
    try:
        return (0, int(value), "")
    except ValueError:
        return (1, 0, value)


def build_rules(windows: list[dict[str, str]], connected: list[str]) -> str:
    """Render the managed Lua block binding saved workspaces to monitors."""
    pairs = set()
    for window in windows:
        monitor = window.get("monitor", "")
        workspace = window.get("workspace", "")
        if not monitor or not workspace or monitor not in connected:
            continue
        pairs.add((workspace, monitor))
    def q(value: str) -> str:
        return json.dumps(value, ensure_ascii=False)

    lines = [START]
    for workspace, monitor in sorted(pairs, key=lambda pair: (_workspace_key(pair[0]), pair[1])):
        lines.append('hl.workspace_rule({ workspace = %s, monitor = %s })'
                     % (q(workspace), q(monitor)))
    lines.append(END)
    return "\n".join(lines) + "\n"


def render_file(existing: str, block: str) -> str:
    """Replace the managed block, preserving everything outside its markers."""
    if START in existing and END in existing:
        before = existing[:existing.index(START)]
        after = existing[existing.index(END) + len(END):]
        existing = before + after.lstrip("\n")
    else:
        existing = existing.rstrip("\n")
    if existing:
        return existing.rstrip("\n") + "\n" + block
    return block


def missing_windows(windows: list[dict[str, str]], clients_json: str,
                    live: list[str]) -> list[dict[str, str]]:
    """Return saved windows not present in the live client list.

    Both `hyprctl -j clients` objects and explicit `CLASS:WS` entries count as
    live windows. Matching is by multiset so two windows of the same class on
    different workspaces stay distinct.
    """
    present = collections.Counter()
    for entry in live:
        if ":" in entry:
            present[tuple(entry.rsplit(":", 1))] += 1
    try:
        clients = json.loads(clients_json or "[]")
    except (TypeError, ValueError):
        clients = []
    for client in clients:
        if not isinstance(client, dict):
            continue
        klass = str(client.get("class", ""))
        workspace = client.get("workspace") or {}
        name = str(workspace.get("name", "")) if isinstance(workspace, dict) else str(workspace)
        if klass and name:
            present[(klass, name)] += 1

    missing = []
    for window in windows:
        if not window.get("launch_cmd", "").strip():
            continue
        key = (window.get("app_id", ""), window.get("workspace", ""))
        if present[key]:
            present[key] -= 1
            continue
        missing.append(window)
    return missing


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    rules = sub.add_parser("rules", help="print the managed Lua block")
    rules.add_argument("--session", required=True, type=Path)
    rules.add_argument("--monitors-json", required=True)

    write = sub.add_parser("write", help="write the managed block into a Lua file")
    write.add_argument("--session", required=True, type=Path)
    write.add_argument("--monitors-json", required=True)
    write.add_argument("--file", required=True, type=Path)

    missing = sub.add_parser("missing", help="list saved windows that are not live")
    missing.add_argument("--session", required=True, type=Path)
    missing.add_argument("--clients-json", default="[]")
    missing.add_argument("--live", action="append", default=[])

    args = parser.parse_args()
    windows = read_windows(args.session)

    if args.command == "rules":
        try:
            monitors = [m.get("name", "") for m in json.loads(args.monitors_json)]
        except (TypeError, ValueError):
            monitors = []
        print(build_rules(windows, monitors), end="")
    elif args.command == "write":
        try:
            monitors = [m.get("name", "") for m in json.loads(args.monitors_json)]
        except (TypeError, ValueError):
            monitors = []
        try:
            existing = args.file.read_text(encoding="utf-8")
        except OSError:
            existing = ""
        args.file.parent.mkdir(parents=True, exist_ok=True)
        args.file.write_text(render_file(existing, build_rules(windows, monitors)),
                             encoding="utf-8")
    elif args.command == "missing":
        print(json.dumps(missing_windows(windows, args.clients_json, args.live)))


if __name__ == "__main__":
    main()
