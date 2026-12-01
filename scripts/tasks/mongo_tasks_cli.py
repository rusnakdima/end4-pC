#!/usr/bin/env python3
"""Local MongoDB task bridge using the Atlas Data API."""

import argparse
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

from scripts.tasks.google_tasks_cli import snapshot, print_snapshot
from scripts.tasks.task_mirror import Mirror

DATA_API_BASE = "https://data.mongodb-api.com/app"
CONFIG_PATH = pathlib.Path.home() / ".config/hypr/custom/mongo-tasks/config.json"
STATE_DIR = pathlib.Path(
    os.environ.get("XDG_STATE_HOME", str(pathlib.Path.home() / ".local/state"))
)
MIRROR_PATH = STATE_DIR / "end4-pC/user/mongo-tasks.json"
DEFAULT_LIST = {"id": "mongo", "title": "MongoDB tasks"}


def load_config(path):
    try:
        with pathlib.Path(path).open("r", encoding="utf-8") as handle:
            config = json.load(handle)
    except (OSError, ValueError):
        return {}
    return config if isinstance(config, dict) else {}


def save_config(path, config):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump(config, handle, indent=2, sort_keys=True)
        handle.write("\n")
    os.chmod(path, 0o600)


def mongo_api_transport(url, method="POST", body=None, api_key=None):
    data = None
    headers = {"Accept": "application/json"}
    if api_key:
        headers["api-key"] = api_key
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            raw = response.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")
        raise RuntimeError(f"MongoDB request failed: {detail}") from error
    except (urllib.error.URLError, TimeoutError) as error:
        raise RuntimeError(f"MongoDB request failed: {error}") from error
    if not raw:
        return {}
    try:
        payload = json.loads(raw)
    except ValueError as error:
        raise RuntimeError("MongoDB returned invalid JSON") from error
    return payload if isinstance(payload, dict) else {}


def validate_connection(config, transport=None):
    transport = transport or mongo_api_transport
    required = ("api_key", "app_id", "data_source", "database", "collection")
    for key in required:
        if not str(config.get(key, "")).strip():
            return False, f"missing {key}"
    url = f"{DATA_API_BASE}/{config['app_id']}/endpoint/data/v1/action/find"
    body = {
        "dataSource": config["data_source"],
        "database": config["database"],
        "collection": config["collection"],
        "filter": {},
        "limit": 1,
    }
    try:
        transport(url, method="POST", body=body, api_key=config["api_key"])
    except Exception as error:  # noqa: BLE001 - CLI reports any transport failure
        return False, str(error)
    return True, ""


def command_status(args):
    config = load_config(args.config_file)
    mirror = Mirror(args.mirror_file)
    connected = bool(config) and all(
        str(config.get(key, "")).strip()
        for key in ("api_key", "app_id", "data_source", "database", "collection")
    )
    payload = snapshot(
        "status",
        vars(args),
        connected=connected,
        lists=list(mirror.data.get("lists") or []) if connected else [],
        currentListId=str(mirror.data.get("currentListId", "") or "") if connected else "",
        tasks=list(mirror.data.get("tasks") or []) if connected else [],
        pending=list(mirror.data.get("pending") or []) if connected else [],
    )
    print_snapshot(payload)
    return 0


def command_login(args, transport=None):
    config = {
        "api_key": str(getattr(args, "api_key", "") or "").strip(),
        "app_id": str(getattr(args, "app_id", "") or "").strip(),
        "data_source": str(getattr(args, "data_source", "") or "").strip(),
        "database": str(getattr(args, "database", "") or "").strip(),
        "collection": str(getattr(args, "collection", "") or "").strip(),
    }
    ok, error = validate_connection(config, transport)
    if not ok:
        safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
        print_snapshot(snapshot("login", safe_args, ok=False, error=error))
        return 1
    save_config(args.config_file, config)
    mirror = Mirror(args.mirror_file)
    mirror.data["lists"] = [dict(DEFAULT_LIST)]
    mirror.data["currentListId"] = "mongo"
    mirror.data["tasks"] = []
    mirror.data["pending"] = []
    mirror.data["localImportDone"] = False
    mirror.save()
    safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
    print_snapshot(snapshot("login", safe_args, connected=True, lists=[dict(DEFAULT_LIST)], currentListId="mongo"))
    return 0


def command_logout(args):
    try:
        pathlib.Path(args.config_file).unlink()
    except FileNotFoundError:
        pass
    print_snapshot(snapshot("logout", vars(args), connected=False))
    return 0


def build_parser():
    parser = argparse.ArgumentParser(description="MongoDB local task bridge")
    parser.add_argument("--config-file", default=str(CONFIG_PATH))
    parser.add_argument("--mirror-file", default=str(MIRROR_PATH))
    subparsers = parser.add_subparsers(dest="command", required=True)

    subparsers.add_parser("status")
    login_parser = subparsers.add_parser("login")
    login_parser.add_argument("--api-key", dest="api_key", default="")
    login_parser.add_argument("--app-id", dest="app_id", default="")
    login_parser.add_argument("--data-source", dest="data_source", default="")
    login_parser.add_argument("--database", dest="database", default="")
    login_parser.add_argument("--collection", dest="collection", default="")
    subparsers.add_parser("logout")
    return parser


def main(argv=None, transport=None):
    args = build_parser().parse_args(argv)
    handlers = {
        "status": lambda a: command_status(a),
        "login": lambda a: command_login(a, transport),
        "logout": lambda a: command_logout(a),
    }
    handler = handlers.get(args.command)
    if handler is None:
        print_snapshot(snapshot(args.command, vars(args), ok=False, error="unknown command"))
        return 1
    return handler(args)


if __name__ == "__main__":
    sys.exit(main())