#!/usr/bin/env python3
"""Deterministic fake MongoDB task CLI for hosted QML tests."""

import argparse
import json
import os
import sys


def parse_args(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--config-file", dest="config_file", default="")
    parser.add_argument("--mirror-file", dest="mirror_file", default="")
    parser.add_argument("command", nargs="?")
    parser.add_argument("args", nargs=argparse.REMAINDER)
    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv if argv is not None else sys.argv[1:])
    command = args.command or "status"
    command_args = list(args.args)
    # Remove a leading "--" inserted by argparse REMAINDER.
    if command_args and command_args[0] == "--":
        command_args = command_args[1:]

    connected = command != "logout"
    mirror_path = args.mirror_file
    current_list_id = "mongo"
    if mirror_path and os.path.exists(mirror_path):
        try:
            with open(mirror_path, "r", encoding="utf-8") as handle:
                mirror = json.load(handle)
            if isinstance(mirror, dict):
                current_list_id = mirror.get("currentListId") or current_list_id
        except (OSError, ValueError):
            pass

    if command == "select" and "--list-id" in command_args:
        index = command_args.index("--list-id")
        if index + 1 < len(command_args):
            current_list_id = command_args[index + 1]
            if mirror_path:
                os.makedirs(os.path.dirname(mirror_path), exist_ok=True)
                with open(mirror_path, "w", encoding="utf-8") as handle:
                    json.dump({"currentListId": current_list_id, "lists": [{"id": "mongo", "title": "MongoDB tasks"}]}, handle)

    payload = {
        "ok": True,
        "command": command,
        "args": command_args,
        "connected": connected,
        "error": "",
        "lists": [{"id": "mongo", "title": "MongoDB tasks"}],
        "currentListId": current_list_id,
        "tasks": [{"googleId": "m1", "listId": "mongo", "content": "Milk", "done": False, "due": "", "notes": "", "etag": "m1"}],
        "pending": [],
    }
    print(json.dumps(payload, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())