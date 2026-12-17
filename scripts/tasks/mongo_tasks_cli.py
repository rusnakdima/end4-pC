#!/usr/bin/env python3
"""Local MongoDB task bridge using the Atlas Data API."""

import argparse
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request
import uuid

# The shell launches this file by absolute path from an arbitrary working
# directory, so the repository root must be importable explicitly.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2]))

from scripts.tasks.google_tasks_cli import mirror_snapshot, print_snapshot, snapshot
from scripts.tasks.task_mirror import Mirror

DATA_API_BASE = "https://data.mongodb-api.com/app"
CONFIG_PATH = pathlib.Path.home() / ".config/hypr/custom/mongo-tasks/config.json"
STATE_DIR = pathlib.Path(
    os.environ.get("XDG_STATE_HOME", str(pathlib.Path.home() / ".local/state"))
)
MIRROR_PATH = STATE_DIR / "end4-pC/user/mongo-tasks.json"
DEFAULT_LIST = {"id": "mongo", "title": "MongoDB tasks"}
LOCAL_DEFAULTS = {"host": "127.0.0.1", "port": 27017, "database": "end4pc", "collection": "tasks"}


def is_local_config(config):
    return str(config.get("mode", "")).strip().lower() == "local" or bool(
        str(config.get("host", "")).strip()
    )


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
    if is_local_config(config):
        try:
            LocalMongoTasksClient(config).ping()
        except Exception as error:  # noqa: BLE001 - CLI reports any transport failure
            return False, str(error)
        return True, ""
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
    connected = bool(
        str(config.get("host", "")).strip() and str(config.get("database", "")).strip()
        and str(config.get("collection", "")).strip()
    ) if is_local_config(config) else bool(config) and all(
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
    host = str(getattr(args, "host", "") or "").strip()
    if host:
        try:
            port = int(str(getattr(args, "port", "") or LOCAL_DEFAULTS["port"]))
        except ValueError:
            port = 0
        config = {
            "mode": "local",
            "host": host,
            "port": port,
            "database": str(getattr(args, "database", "") or LOCAL_DEFAULTS["database"]).strip(),
            "collection": str(getattr(args, "collection", "") or LOCAL_DEFAULTS["collection"]).strip(),
        }
        ok, error = (False, "invalid port") if port <= 0 else validate_connection(config)
        if not ok:
            safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
            print_snapshot(snapshot("login", safe_args, ok=False, error=error))
            return 1
        save_config(args.config_file, config)
        mirror = Mirror(args.mirror_file)
        client = client_for_config(config)
        mirror.sync(client)
        safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
        print_snapshot(
            mirror_snapshot(
                "login", argparse.Namespace(**safe_args), mirror, {}, connected=True
            )
        )
        return 0
    existing = load_config(args.config_file)
    config = {
        "api_key": str(getattr(args, "api_key", "") or existing.get("api_key", "") or "").strip(),
        "app_id": str(getattr(args, "app_id", "") or existing.get("app_id", "") or "").strip(),
        "data_source": str(getattr(args, "data_source", "") or existing.get("data_source", "") or "").strip(),
        "database": str(getattr(args, "database", "") or existing.get("database", "") or "").strip(),
        "collection": str(getattr(args, "collection", "") or existing.get("collection", "") or "").strip(),
    }
    ok, error = validate_connection(config, transport)
    if not ok:
        safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
        print_snapshot(snapshot("login", safe_args, ok=False, error=error))
        return 1
    save_config(args.config_file, config)
    mirror = Mirror(args.mirror_file)
    client = MongoTasksClient(config, transport)
    mirror.sync(client)
    safe_args = {key: value for key, value in vars(args).items() if key != "api_key"}
    print_snapshot(
        mirror_snapshot(
            "login", argparse.Namespace(**safe_args), mirror, {}, connected=True
        )
    )
    return 0


def command_logout(args):
    for target in (args.config_file, args.mirror_file):
        try:
            pathlib.Path(target).unlink()
        except FileNotFoundError:
            pass
    print_snapshot(snapshot("logout", vars(args), connected=False))
    return 0


def task_from_document(document):
    doc_id = str(document.get("_id", ""))
    return {
        "id": doc_id,
        "title": str(document.get("content", "") or ""),
        "status": "completed" if document.get("done") is True else "needsAction",
        "due": str(document.get("due", "") or ""),
        "notes": str(document.get("notes", "") or ""),
        "etag": doc_id,
    }


class MongoTasksClient:
    def __init__(self, config, transport=None):
        self.config = config
        self.transport = transport or mongo_api_transport

    def _request(self, action, body):
        url = f"{DATA_API_BASE}/{self.config['app_id']}/endpoint/data/v1/action/{action}"
        payload = dict(body)
        payload.setdefault("dataSource", self.config["data_source"])
        payload.setdefault("database", self.config["database"])
        payload.setdefault("collection", self.config["collection"])
        return self.transport(url, method="POST", body=payload, api_key=self.config["api_key"])

    def list_tasklists(self):
        return [{"id": "mongo", "title": "MongoDB tasks"}]

    def list_tasks(self, list_id):
        payload = self._request("find", {"filter": {}, "limit": 1000})
        return [task_from_document(document) for document in payload.get("documents") or []]

    def insert_task(self, list_id, title):
        doc_id = uuid.uuid4().hex
        payload = self._request(
            "insertOne",
            {"document": {"_id": doc_id, "content": str(title), "done": False}},
        )
        return {"id": str(payload.get("insertedId") or doc_id)}

    def patch_task(self, list_id, task_id, fields):
        update = {"$set": {}}
        if "status" in fields:
            update["$set"]["done"] = fields["status"] == "completed"
        if "title" in fields:
            update["$set"]["content"] = fields["title"]
        if "notes" in fields:
            update["$set"]["notes"] = fields["notes"]
        if "due" in fields:
            update["$set"]["due"] = fields["due"]
        self._request(
            "updateOne",
            {"filter": {"_id": task_id}, "update": update, "upsert": False},
        )
        return {"id": task_id}

    def delete_task(self, list_id, task_id):
        self._request("deleteOne", {"filter": {"_id": task_id}})
        return {}


class LocalMongoTasksClient:
    """Same task surface as MongoTasksClient, backed by the local mongod via pymongo."""

    def __init__(self, config):
        from pymongo import MongoClient

        host = str(config.get("host") or LOCAL_DEFAULTS["host"])
        port = int(config.get("port") or LOCAL_DEFAULTS["port"])
        database = str(config.get("database") or LOCAL_DEFAULTS["database"])
        collection = str(config.get("collection") or LOCAL_DEFAULTS["collection"])
        self.collection = MongoClient(host, port, serverSelectionTimeoutMS=3000)[database][collection]

    def ping(self):
        self.collection.database.client.admin.command("ping")

    def list_tasklists(self):
        return [{"id": "mongo", "title": "MongoDB tasks"}]

    def list_tasks(self, list_id):
        return [task_from_document(document) for document in self.collection.find({}).limit(1000)]

    def insert_task(self, list_id, title):
        doc_id = uuid.uuid4().hex
        self.collection.insert_one({"_id": doc_id, "content": str(title), "done": False})
        return {"id": doc_id}

    def patch_task(self, list_id, task_id, fields):
        update = {}
        if "status" in fields:
            update["done"] = fields["status"] == "completed"
        if "title" in fields:
            update["content"] = fields["title"]
        if "notes" in fields:
            update["notes"] = fields["notes"]
        if "due" in fields:
            update["due"] = fields["due"]
        self.collection.update_one({"_id": task_id}, {"$set": update})
        return {"id": task_id}

    def delete_task(self, list_id, task_id):
        self.collection.delete_one({"_id": task_id})
        return {}


def client_for_config(config, transport=None):
    if is_local_config(config):
        return LocalMongoTasksClient(config)
    return MongoTasksClient(config, transport)


def build_client(args, transport=None):
    return client_for_config(load_config(args.config_file), transport)


def ensure_sync(client, mirror, args, force=False):
    """Sync once to discover the list, optionally import local tasks, sync again."""
    mirror.sync(client)
    local_todo = str(getattr(args, "local_todo", "") or "").strip()
    if local_todo:
        mirror.import_local_todo(
            local_todo,
            str(mirror.data.get("currentListId", "") or ""),
            force=force,
        )
        mirror.sync(client)


def command_sync(args, transport=None):
    mirror = Mirror(args.mirror_file)
    try:
        client = build_client(args, transport)
        if not load_config(args.config_file):
            raise RuntimeError("MongoDB is not connected")
        ensure_sync(client, mirror, args)
        print_snapshot(mirror_snapshot("sync", args, mirror, {} , connected=True, lists=list(mirror.data.get("lists") or [])))
        return 0
    except Exception as error:
        config = load_config(args.config_file)
        connected = bool(config)
        print_snapshot(
            mirror_snapshot(
                "sync", args, mirror, {}, ok=False, error=str(error),
                connected=connected,
                lists=list(mirror.data.get("lists") or []) if connected else [],
            )
        )
        return 1


def command_import_local(args, transport=None):
    """Explicit re-import: new local items only, even after an earlier import."""
    mirror = Mirror(args.mirror_file)
    try:
        client = build_client(args, transport)
        if not load_config(args.config_file):
            raise RuntimeError("MongoDB is not connected")
        if not str(getattr(args, "local_todo", "") or "").strip():
            raise RuntimeError("local todo path is required")
        ensure_sync(client, mirror, args, force=True)
        print_snapshot(mirror_snapshot("import-local", args, mirror, {}, connected=True))
        return 0
    except Exception as error:
        config = load_config(args.config_file)
        connected = bool(config)
        print_snapshot(
            mirror_snapshot(
                "import-local", args, mirror, {}, ok=False, error=str(error),
                connected=connected,
                lists=list(mirror.data.get("lists") or []) if connected else [],
            )
        )
        return 1


def command_lists(args, transport=None):
    mirror = Mirror(args.mirror_file)
    if not mirror.data.get("lists"):
        try:
            return command_sync(args, transport)
        except Exception as error:
            print_snapshot(mirror_snapshot("lists", args, mirror, {}, ok=False, error=str(error)))
            return 1
    print_snapshot(mirror_snapshot("lists", args, mirror, {}, connected=True))
    return 0


def command_select(args, transport=None):
    mirror = Mirror(args.mirror_file)
    list_id = str(getattr(args, "list_id", "") or "").strip()
    if not list_id:
        print_snapshot(mirror_snapshot("select", args, mirror, {}, ok=False, error="list id is required"))
        return 1
    if mirror.data.get("lists") and list_id not in [str(item.get("id", "")) for item in mirror.data["lists"]]:
        print_snapshot(mirror_snapshot("select", args, mirror, {}, ok=False, error="unknown task list"))
        return 1
    mirror.data["currentListId"] = list_id
    mirror.save()
    print_snapshot(mirror_snapshot("select", args, mirror, {}, connected=True))
    return 0


def command_add(args, transport=None):
    mirror = Mirror(args.mirror_file)
    title = str(getattr(args, "title", "") or "").strip()
    if not title:
        print_snapshot(mirror_snapshot("add", args, mirror, {}, ok=False, error="title is required"))
        return 1
    list_id = str(getattr(args, "list_id", "") or mirror.data.get("currentListId", "") or "mongo")
    mirror.queue({"type": "add", "listId": list_id, "title": title})
    try:
        client = build_client(args, transport)
        if not load_config(args.config_file):
            raise RuntimeError("MongoDB is not connected")
        mirror.sync(client)
        print_snapshot(mirror_snapshot("add", args, mirror, {}, connected=True))
        return 0
    except Exception as error:
        connected = bool(load_config(args.config_file))
        print_snapshot(
            mirror_snapshot("add", args, mirror, {}, ok=False, error=str(error), connected=connected)
        )
        return 1


def command_set_done(args, transport, done):
    mirror = Mirror(args.mirror_file)
    task_id = str(getattr(args, "task_id", "") or "").strip()
    if not task_id:
        print_snapshot(mirror_snapshot(args.command, args, mirror, {}, ok=False, error="task id is required"))
        return 1
    list_id = str(getattr(args, "list_id", "") or mirror.data.get("currentListId", "") or "mongo")
    for task in mirror.data.get("tasks") or []:
        if task.get("googleId") == task_id:
            list_id = str(task.get("listId") or list_id)
            break
    mirror.queue(
        {
            "type": "patch",
            "listId": list_id,
            "googleId": task_id,
            "status": "completed" if done else "needsAction",
        }
    )
    try:
        client = build_client(args, transport)
        if not load_config(args.config_file):
            raise RuntimeError("MongoDB is not connected")
        mirror.sync(client)
        print_snapshot(mirror_snapshot(args.command, args, mirror, {}, connected=True))
        return 0
    except Exception as error:
        connected = bool(load_config(args.config_file))
        print_snapshot(
            mirror_snapshot(args.command, args, mirror, {}, ok=False, error=str(error), connected=connected)
        )
        return 1


def command_delete(args, transport=None):
    mirror = Mirror(args.mirror_file)
    task_id = str(getattr(args, "task_id", "") or "").strip()
    if not task_id:
        print_snapshot(mirror_snapshot("delete", args, mirror, {}, ok=False, error="task id is required"))
        return 1
    list_id = str(getattr(args, "list_id", "") or mirror.data.get("currentListId", "") or "mongo")
    for task in mirror.data.get("tasks") or []:
        if task.get("googleId") == task_id:
            list_id = str(task.get("listId") or list_id)
            break
    mirror.queue({"type": "delete", "listId": list_id, "googleId": task_id})
    try:
        client = build_client(args, transport)
        if not load_config(args.config_file):
            raise RuntimeError("MongoDB is not connected")
        mirror.sync(client)
        print_snapshot(mirror_snapshot("delete", args, mirror, {}, connected=True))
        return 0
    except Exception as error:
        connected = bool(load_config(args.config_file))
        print_snapshot(
            mirror_snapshot("delete", args, mirror, {}, ok=False, error=str(error), connected=connected)
        )
        return 1


def build_parser():
    parser = argparse.ArgumentParser(description="MongoDB local task bridge")
    parser.add_argument("--config-file", default=str(CONFIG_PATH))
    parser.add_argument("--mirror-file", default=str(MIRROR_PATH))
    subparsers = parser.add_subparsers(dest="command", required=True)

    subparsers.add_parser("status")
    login_parser = subparsers.add_parser("login")
    login_parser.add_argument("--api-key", dest="api_key", default="")
    login_parser.add_argument("--app-id", dest="app_id", default="")
    login_parser.add_argument("--host", default="")
    login_parser.add_argument("--port", default="")
    login_parser.add_argument("--data-source", dest="data_source", default="")
    login_parser.add_argument("--database", dest="database", default="")
    login_parser.add_argument("--collection", dest="collection", default="")

    sync_parser = subparsers.add_parser("sync")
    sync_parser.add_argument("--local-todo", dest="local_todo", default="")
    subparsers.add_parser("lists")
    import_local_parser = subparsers.add_parser("import-local")
    import_local_parser.add_argument("--local-todo", dest="local_todo", default="")
    select_parser = subparsers.add_parser("select")
    select_parser.add_argument("--list-id", dest="list_id", default="")
    add_parser = subparsers.add_parser("add")
    add_parser.add_argument("--title", default="")
    add_parser.add_argument("--list-id", dest="list_id", default="")
    complete_parser = subparsers.add_parser("complete")
    complete_parser.add_argument("--task-id", dest="task_id", default="")
    complete_parser.add_argument("--list-id", dest="list_id", default="")
    uncomplete_parser = subparsers.add_parser("uncomplete")
    uncomplete_parser.add_argument("--task-id", dest="task_id", default="")
    uncomplete_parser.add_argument("--list-id", dest="list_id", default="")
    delete_parser = subparsers.add_parser("delete")
    delete_parser.add_argument("--task-id", dest="task_id", default="")
    delete_parser.add_argument("--list-id", dest="list_id", default="")
    subparsers.add_parser("logout")
    return parser


def main(argv=None, transport=None):
    args = build_parser().parse_args(argv)
    handlers = {
        "status": lambda a: command_status(a),
        "login": lambda a: command_login(a, transport),
        "logout": lambda a: command_logout(a),
        "sync": lambda a: command_sync(a, transport),
        "import-local": lambda a: command_import_local(a, transport),
        "lists": lambda a: command_lists(a, transport),
        "select": lambda a: command_select(a, transport),
        "add": lambda a: command_add(a, transport),
        "complete": lambda a: command_set_done(a, transport, True),
        "uncomplete": lambda a: command_set_done(a, transport, False),
        "delete": lambda a: command_delete(a, transport),
    }
    handler = handlers.get(args.command)
    if handler is None:
        print_snapshot(snapshot(args.command, vars(args), ok=False, error="unknown command"))
        return 1
    return handler(args)


if __name__ == "__main__":
    sys.exit(main())
