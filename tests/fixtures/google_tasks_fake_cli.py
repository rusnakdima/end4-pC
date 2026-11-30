#!/usr/bin/env python3
"""Deterministic fake Google Tasks CLI for hosted QML tests."""

import argparse
import json
import sys


DEFAULT_LISTS = [
    {"id": "l1", "title": "List 1"},
    {"id": "l2", "title": "List 2"},
]

DEFAULT_TASKS = [
    {
        "googleId": "t1",
        "listId": "l1",
        "content": "Milk",
        "done": False,
        "due": "",
        "notes": "",
        "etag": "e1",
    },
    {
        "googleId": "t2",
        "listId": "l2",
        "content": "Bread",
        "done": False,
        "due": "",
        "notes": "",
        "etag": "e2",
    },
]


def parse_args(argv):
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--client-file", default="")
    parser.add_argument("--token-file", default="")
    parser.add_argument("--mirror-file", default="")
    parser.add_argument("command", nargs="?")
    parser.add_argument("remainder", nargs=argparse.REMAINDER)
    return parser.parse_args(argv)


def load_mirror(path):
    if not path:
        return {}
    try:
        with open(path, encoding="utf-8") as handle:
            data = json.load(handle)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def save_mirror(path, data):
    if not path:
        return
    with open(path, "w", encoding="utf-8") as handle:
        json.dump(data, handle)


def option_value(args, name):
    if name in args:
        index = args.index(name)
        if index + 1 < len(args):
            return args[index + 1]
    return ""


def main():
    parsed = parse_args(sys.argv[1:])
    command = parsed.command or "status"
    args = list(parsed.remainder)
    mirror_path = parsed.mirror_file
    mirror = load_mirror(mirror_path)
    current_list_id = mirror.get("currentListId", "l1")

    if command == "select":
        selected = option_value(args, "--list-id")
        if selected:
            current_list_id = selected
            mirror["currentListId"] = current_list_id
            save_mirror(mirror_path, mirror)

    snapshot = {
        "ok": True,
        "command": command,
        "args": args,
        "connected": command != "logout",
        "error": "",
        "lists": DEFAULT_LISTS,
        "currentListId": current_list_id,
        "tasks": DEFAULT_TASKS,
        "pending": 0,
    }
    json.dump(snapshot, sys.stdout)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
