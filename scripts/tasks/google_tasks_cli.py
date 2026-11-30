#!/usr/bin/env python3
"""Local Google Tasks bridge: OAuth/PKCE, token storage, and CLI snapshots."""

import argparse
import base64
import hashlib
import json
import os
import pathlib
import secrets
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, HTTPServer

AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"
REVOKE_URL = "https://oauth2.googleapis.com/revoke"
API_BASE = "https://tasks.googleapis.com/tasks/v1"
SCOPE = "https://www.googleapis.com/auth/tasks"
CONFIG_PATH = pathlib.Path.home() / ".config/hypr/custom/google-tasks/client.json"
STATE_DIR = pathlib.Path(
    os.environ.get("XDG_STATE_HOME", str(pathlib.Path.home() / ".local/state"))
)
TOKEN_PATH = STATE_DIR / "end4-pC/user/google-tasks-token.json"
MIRROR_PATH = STATE_DIR / "end4-pC/user/google-tasks.json"


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def make_pkce():
    verifier = b64url(secrets.token_bytes(32))
    challenge = b64url(hashlib.sha256(verifier.encode("ascii")).digest())
    return {"verifier": verifier, "challenge": challenge}


def build_auth_url(client_id, redirect_uri, state, challenge):
    query = urllib.parse.urlencode(
        {
            "response_type": "code",
            "client_id": client_id,
            "redirect_uri": redirect_uri,
            "scope": SCOPE,
            "state": state,
            "code_challenge": challenge,
            "code_challenge_method": "S256",
            "access_type": "offline",
            "prompt": "consent",
        }
    )
    return f"{AUTH_URL}?{query}"


def validate_callback_state(actual, expected):
    return secrets.compare_digest(actual or "", expected or "")


class TokenStore:
    def __init__(self, path):
        self.path = pathlib.Path(path)

    def load(self):
        try:
            with self.path.open("r", encoding="utf-8") as handle:
                token = json.load(handle)
        except (OSError, ValueError):
            return {}
        return token if isinstance(token, dict) else {}

    def save(self, token):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(
            self.path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600
        )
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(token, handle, indent=2, sort_keys=True)
            handle.write("\n")
        os.chmod(self.path, 0o600)

    def clear(self):
        try:
            self.path.unlink()
        except FileNotFoundError:
            pass


def token_transport(url, data):
    body = urllib.parse.urlencode(data).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=body,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            payload = json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")
        raise RuntimeError(f"Google token request failed: {detail}") from error
    except (urllib.error.URLError, TimeoutError, ValueError) as error:
        raise RuntimeError(f"Google token request failed: {error}") from error
    if not isinstance(payload, dict):
        raise RuntimeError("Google token request returned invalid JSON")
    return payload


def refresh_access_token(token, client_id, client_secret, transport):
    result = dict(token)
    response = transport(
        TOKEN_URL,
        {
            "grant_type": "refresh_token",
            "refresh_token": token.get("refresh_token", ""),
            "client_id": client_id,
            "client_secret": client_secret,
        },
    )
    if "access_token" not in response:
        raise RuntimeError(
            response.get("error_description") or response.get("error") or "token refresh failed"
        )
    result["access_token"] = response["access_token"]
    if response.get("refresh_token"):
        result["refresh_token"] = response["refresh_token"]
    if response.get("expires_in") is not None:
        result["expires_at"] = time.time() + int(response["expires_in"])
    result.pop("error", None)
    return result


def load_client(path):
    try:
        with pathlib.Path(path).open("r", encoding="utf-8") as handle:
            config = json.load(handle)
    except (OSError, ValueError) as error:
        raise RuntimeError(f"cannot read Google Tasks client config: {error}") from error
    # Google Cloud Console downloads wrap the credentials in "installed" (or
    # "web"); older hand-written configs used the flat shape.
    for wrapper in ("installed", "web"):
        wrapped = config.get(wrapper)
        if isinstance(wrapped, dict):
            config = wrapped
            break
    client_id = str(config.get("client_id", "")).strip()
    if not client_id:
        raise RuntimeError("Google Tasks client config has no client_id")
    return client_id, str(config.get("client_secret", "") or "")


def snapshot(command, args, **overrides):
    result = {
        "ok": True,
        "command": command,
        "args": dict(args),
        "connected": False,
        "error": "",
        "lists": [],
        "currentListId": "",
        "tasks": [],
        "pending": [],
    }
    result.update(overrides)
    return result


def print_snapshot(payload):
    print(json.dumps(payload, ensure_ascii=False, sort_keys=True))


def normalize_token(token):
    result = dict(token)
    if "expires_at" not in result and result.get("expires_in") is not None:
        result["expires_at"] = time.time() + int(result["expires_in"])
    return result


def is_connected(token):
    if not token.get("access_token"):
        return False
    if token.get("refresh_token"):
        return True
    expires_at = token.get("expires_at")
    return expires_at is None or float(expires_at) > time.time()


def api_transport(url, method="GET", body=None, token=None):
    headers = {"Accept": "application/json"}
    data = None
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            raw = response.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        detail = error.read().decode("utf-8", "replace")
        raise RuntimeError(f"Google Tasks request failed: {detail}") from error
    except (urllib.error.URLError, TimeoutError) as error:
        raise RuntimeError(f"Google Tasks request failed: {error}") from error
    if not raw:
        return {}
    try:
        payload = json.loads(raw)
    except ValueError as error:
        raise RuntimeError("Google Tasks returned invalid JSON") from error
    return payload if isinstance(payload, dict) else {}


class GoogleTasksClient:
    def __init__(self, token_store, client_id, client_secret, transport=None):
        self.token_store = token_store
        self.client_id = client_id
        self.client_secret = client_secret
        self.transport = transport or api_transport

    def access_token(self):
        token = self.token_store.load()
        if is_connected(token):
            return token["access_token"]
        if not token.get("refresh_token"):
            return ""
        refreshed = refresh_access_token(
            token, self.client_id, self.client_secret, token_transport
        )
        self.token_store.save(refreshed)
        return refreshed.get("access_token", "")

    def request(self, method, path, body=None):
        token = self.access_token()
        if not token:
            raise RuntimeError("Google Tasks is not connected")
        return self.transport(
            API_BASE + path, method=method, body=body, token=token
        )

    def list_tasklists(self):
        payload = self.request("GET", "/users/@me/lists")
        return list(payload.get("items") or [])

    def list_tasks(self, list_id):
        quoted = urllib.parse.quote(list_id, safe="")
        payload = self.request("GET", f"/lists/{quoted}/tasks")
        return list(payload.get("items") or [])

    def insert_task(self, list_id, title):
        quoted = urllib.parse.quote(list_id, safe="")
        return self.request(
            "POST", f"/lists/{quoted}/tasks", {"title": str(title)}
        )

    def patch_task(self, list_id, task_id, fields):
        quoted_list = urllib.parse.quote(list_id, safe="")
        quoted_task = urllib.parse.quote(task_id, safe="")
        return self.request(
            "PATCH", f"/lists/{quoted_list}/tasks/{quoted_task}", dict(fields)
        )

    def delete_task(self, list_id, task_id):
        quoted_list = urllib.parse.quote(list_id, safe="")
        quoted_task = urllib.parse.quote(task_id, safe="")
        self.request("DELETE", f"/lists/{quoted_list}/tasks/{quoted_task}")
        return {}


class Mirror:
    DEFAULT = {
        "lists": [],
        "currentListId": "",
        "tasks": [],
        "pending": [],
        "localImportDone": False,
    }

    def __init__(self, path):
        self.path = pathlib.Path(path)
        self.data = {
            key: list(value) if isinstance(value, list) else value
            for key, value in self.DEFAULT.items()
        }
        self.load()

    def load(self):
        try:
            with self.path.open("r", encoding="utf-8") as handle:
                loaded = json.load(handle)
        except (OSError, ValueError):
            loaded = {}
        if not isinstance(loaded, dict):
            loaded = {}
        for key, value in self.DEFAULT.items():
            candidate = loaded.get(key, value)
            if isinstance(value, list):
                candidate = list(candidate) if isinstance(candidate, list) else list(value)
            self.data[key] = candidate
        return self.data

    def save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self.path.open("w", encoding="utf-8") as handle:
            json.dump(self.data, handle, indent=2, sort_keys=True)
            handle.write("\n")

    def queue(self, op):
        self.data.setdefault("pending", []).append(dict(op))
        self.save()

    def flush(self, client):
        pending = list(self.data.get("pending") or [])
        remaining = []
        for index, op in enumerate(pending):
            try:
                kind = op.get("type")
                if kind == "add":
                    client.insert_task(op.get("listId", ""), op.get("title", ""))
                elif kind == "patch":
                    fields = {
                        key: op[key]
                        for key in ("status", "title", "notes", "due", "etag")
                        if key in op
                    }
                    client.patch_task(
                        op.get("listId", ""), op.get("googleId", ""), fields
                    )
                elif kind == "delete":
                    client.delete_task(op.get("listId", ""), op.get("googleId", ""))
                else:
                    continue
            except Exception:
                # Stop at the first failure; that operation and every later
                # one stay queued in their original order.
                remaining = pending[index:]
                break
        self.data["pending"] = remaining
        self.save()
        return remaining

    def sync(self, client):
        self.flush(client)
        lists = client.list_tasklists()
        tasks = []
        for entry in lists:
            list_id = str(entry.get("id", ""))
            for task in client.list_tasks(list_id):
                tasks.append(
                    {
                        "googleId": str(task.get("id", "")),
                        "listId": list_id,
                        "content": str(task.get("title", "") or ""),
                        "done": task.get("status") == "completed",
                        "due": str(task.get("due", "") or ""),
                        "notes": str(task.get("notes", "") or ""),
                        "etag": str(task.get("etag", "") or ""),
                    }
                )
        list_ids = [str(entry.get("id", "")) for entry in lists]
        current = str(self.data.get("currentListId", "") or "")
        if current not in list_ids:
            current = list_ids[0] if list_ids else ""
        self.data["lists"] = [
            {"id": str(entry.get("id", "")), "title": str(entry.get("title", "") or "")}
            for entry in lists
        ]
        self.data["currentListId"] = current
        self.data["tasks"] = tasks
        self.save()
        return self.data

    def import_local_todo(self, path, list_id):
        if self.data.get("localImportDone"):
            return 0
        try:
            with pathlib.Path(path).open("r", encoding="utf-8") as handle:
                items = json.load(handle)
        except (OSError, ValueError):
            return 0
        if isinstance(items, dict):
            items = items.get("items") or []
        if not isinstance(items, list):
            return 0
        count = 0
        for item in items:
            if not isinstance(item, dict):
                continue
            content = str(item.get("content", "") or "").strip()
            if not content:
                continue
            self.queue(
                {
                    "type": "add",
                    "listId": list_id,
                    "title": content,
                }
            )
            count += 1
        self.data["localImportDone"] = True
        self.save()
        return count


def mirror_snapshot(command, args, mirror, token=None, **overrides):
    result = snapshot(
        command,
        vars(args),
        connected=is_connected(token or {}),
        lists=list(mirror.data.get("lists") or []),
        currentListId=str(mirror.data.get("currentListId", "") or ""),
        tasks=list(mirror.data.get("tasks") or []),
        pending=list(mirror.data.get("pending") or []),
    )
    if mirror.data.get("localImportDone"):
        result["localImportDone"] = True
    result.update(overrides)
    return result


class CallbackHandler(BaseHTTPRequestHandler):
    def __init__(self, *args, holder=None, expected_state="", **kwargs):
        self.holder = holder
        self.expected_state = expected_state
        super().__init__(*args, **kwargs)

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        query = urllib.parse.parse_qs(parsed.query)
        self.holder["code"] = (query.get("code") or [""])[0]
        self.holder["state"] = (query.get("state") or [""])[0]
        self.holder["error"] = (query.get("error") or [""])[0]
        self.holder["done"] = True
        body = b"<html><body><h1>Sign-in complete</h1><p>You can close this window.</p></body></html>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        return


def command_status(args, token_store):
    token = token_store.load()
    mirror = Mirror(args.mirror_file)
    print_snapshot(mirror_snapshot("status", args, mirror, token))
    return 0


def build_client(args, token_store):
    client_id, client_secret = load_client(args.client_file)
    return GoogleTasksClient(token_store, client_id, client_secret)


def ensure_sync(client, mirror, args):
    local_todo = getattr(args, "local_todo", "")
    if local_todo and not mirror.data.get("localImportDone"):
        # Discover/select a list before importing local tasks into it.
        mirror.sync(client)
        mirror.import_local_todo(local_todo, mirror.data.get("currentListId", ""))
    mirror.sync(client)


def command_login(args, token_store):
    client_id, client_secret = load_client(args.client_file)
    pkce = make_pkce()
    state = b64url(secrets.token_bytes(24))
    holder = {"done": False, "code": "", "state": "", "error": ""}

    def handler(*handler_args, **handler_kwargs):
        return CallbackHandler(
            *handler_args,
            holder=holder,
            expected_state=state,
            **handler_kwargs,
        )

    server = HTTPServer(("127.0.0.1", 0), handler)
    server.timeout = 300
    redirect_uri = f"http://127.0.0.1:{server.server_port}/callback"
    url = build_auth_url(client_id, redirect_uri, state, pkce["challenge"])
    try:
        webbrowser.open(url)
        while not holder["done"]:
            server.handle_request()
        if holder["error"]:
            raise RuntimeError(f"Google sign-in failed: {holder['error']}")
        if not validate_callback_state(holder["state"], state):
            raise RuntimeError("Google sign-in state did not match")
        if not holder["code"]:
            raise RuntimeError("Google sign-in returned no authorization code")
        token = token_transport(
            TOKEN_URL,
            {
                "grant_type": "authorization_code",
                "code": holder["code"],
                "redirect_uri": redirect_uri,
                "client_id": client_id,
                "client_secret": client_secret,
                "code_verifier": pkce["verifier"],
            },
        )
        if "access_token" not in token:
            raise RuntimeError(token.get("error_description") or "Google sign-in failed")
        token_store.save(normalize_token(token))
        print_snapshot(snapshot("login", vars(args), connected=True))
        return 0
    except Exception as error:
        print_snapshot(snapshot("login", vars(args), error=str(error), ok=False))
        return 1
    finally:
        server.server_close()


def command_sync(args, token_store):
    mirror = Mirror(args.mirror_file)
    try:
        client = build_client(args, token_store)
        ensure_sync(client, mirror, args)
        print_snapshot(mirror_snapshot("sync", args, mirror, token_store.load()))
        return 0
    except Exception as error:
        print_snapshot(
            mirror_snapshot(
                "sync", args, mirror, token_store.load(), ok=False, error=str(error)
            )
        )
        return 1


def command_lists(args, token_store):
    mirror = Mirror(args.mirror_file)
    if not mirror.data.get("lists"):
        try:
            ensure_sync(build_client(args, token_store), mirror, args)
        except Exception as error:
            print_snapshot(
                mirror_snapshot(
                    "lists", args, mirror, token_store.load(), ok=False, error=str(error)
                )
            )
            return 1
    print_snapshot(mirror_snapshot("lists", args, mirror, token_store.load()))
    return 0


def command_select(args, token_store):
    mirror = Mirror(args.mirror_file)
    list_id = str(getattr(args, "list_id", "") or "").strip()
    if not list_id:
        print_snapshot(
            mirror_snapshot(
                "select", args, mirror, token_store.load(), ok=False,
                error="list id is required",
            )
        )
        return 1
    if mirror.data.get("lists") and list_id not in [
        str(item.get("id", "")) for item in mirror.data["lists"]
    ]:
        print_snapshot(
            mirror_snapshot(
                "select", args, mirror, token_store.load(), ok=False,
                error="unknown task list",
            )
        )
        return 1
    mirror.data["currentListId"] = list_id
    mirror.save()
    print_snapshot(mirror_snapshot("select", args, mirror, token_store.load()))
    return 0


def command_add(args, token_store):
    mirror = Mirror(args.mirror_file)
    title = str(getattr(args, "title", "") or "").strip()
    if not title:
        print_snapshot(
            mirror_snapshot(
                "add", args, mirror, token_store.load(), ok=False,
                error="title is required",
            )
        )
        return 1
    mirror.queue(
        {
            "type": "add",
            "listId": str(getattr(args, "list_id", "") or mirror.data.get("currentListId", "")),
            "title": title,
        }
    )
    try:
        ensure_sync(build_client(args, token_store), mirror, args)
        print_snapshot(mirror_snapshot("add", args, mirror, token_store.load()))
        return 0
    except Exception as error:
        print_snapshot(
            mirror_snapshot(
                "add", args, mirror, token_store.load(), ok=False, error=str(error)
            )
        )
        return 1


def command_set_done(args, token_store, done):
    mirror = Mirror(args.mirror_file)
    task_id = str(getattr(args, "task_id", "") or "").strip()
    if not task_id:
        print_snapshot(
            mirror_snapshot(
                args.command, args, mirror, token_store.load(), ok=False,
                error="task id is required",
            )
        )
        return 1
    etag = ""
    list_id = str(getattr(args, "list_id", "") or mirror.data.get("currentListId", ""))
    for task in mirror.data.get("tasks") or []:
        if task.get("googleId") == task_id:
            etag = str(task.get("etag", "") or "")
            list_id = str(task.get("listId") or list_id)
            break
    mirror.queue(
        {
            "type": "patch",
            "listId": list_id,
            "googleId": task_id,
            "etag": etag,
            "status": "completed" if done else "needsAction",
        }
    )
    try:
        ensure_sync(build_client(args, token_store), mirror, args)
        print_snapshot(mirror_snapshot(args.command, args, mirror, token_store.load()))
        return 0
    except Exception as error:
        print_snapshot(
            mirror_snapshot(
                args.command, args, mirror, token_store.load(), ok=False, error=str(error)
            )
        )
        return 1


def command_delete(args, token_store):
    mirror = Mirror(args.mirror_file)
    task_id = str(getattr(args, "task_id", "") or "").strip()
    if not task_id:
        print_snapshot(
            mirror_snapshot(
                "delete", args, mirror, token_store.load(), ok=False,
                error="task id is required",
            )
        )
        return 1
    list_id = str(getattr(args, "list_id", "") or mirror.data.get("currentListId", ""))
    for task in mirror.data.get("tasks") or []:
        if task.get("googleId") == task_id:
            list_id = str(task.get("listId") or list_id)
            break
    mirror.queue({"type": "delete", "listId": list_id, "googleId": task_id})
    try:
        ensure_sync(build_client(args, token_store), mirror, args)
        print_snapshot(mirror_snapshot("delete", args, mirror, token_store.load()))
        return 0
    except Exception as error:
        print_snapshot(
            mirror_snapshot(
                "delete", args, mirror, token_store.load(), ok=False, error=str(error)
            )
        )
        return 1


def command_logout(args, token_store):
    mirror = Mirror(args.mirror_file)
    token = token_store.load()
    secret = str(token.get("refresh_token") or token.get("access_token") or "")
    if secret:
        try:
            token_transport(REVOKE_URL, {"token": secret})
        except Exception:
            pass
    token_store.clear()
    print_snapshot(mirror_snapshot("logout", args, mirror, {}, connected=False))
    return 0


def build_parser():
    parser = argparse.ArgumentParser(description="Google Tasks local bridge")
    parser.add_argument("--client-file", default=str(CONFIG_PATH))
    parser.add_argument("--token-file", default=str(TOKEN_PATH))
    parser.add_argument("--mirror-file", default=str(MIRROR_PATH))
    subparsers = parser.add_subparsers(dest="command", required=True)

    subparsers.add_parser("status")
    subparsers.add_parser("login")
    sync_parser = subparsers.add_parser("sync")
    sync_parser.add_argument("--local-todo", default="")
    subparsers.add_parser("lists")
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


def main(argv=None):
    args = build_parser().parse_args(argv)
    token_store = TokenStore(args.token_file)
    handlers = {
        "status": command_status,
        "login": command_login,
        "sync": command_sync,
        "lists": command_lists,
        "select": command_select,
        "add": command_add,
        "complete": lambda a, t: command_set_done(a, t, True),
        "uncomplete": lambda a, t: command_set_done(a, t, False),
        "delete": command_delete,
        "logout": command_logout,
    }
    handler = handlers.get(args.command)
    if handler is None:
        print_snapshot(snapshot(args.command, vars(args), ok=False, error="unknown command"))
        return 1
    return handler(args, token_store)


if __name__ == "__main__":
    sys.exit(main())
