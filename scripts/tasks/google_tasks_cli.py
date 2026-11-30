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


def is_connected(token):
    if not token.get("access_token"):
        return False
    expires_at = token.get("expires_at")
    return expires_at is None or float(expires_at) > time.time()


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
    print_snapshot(
        snapshot(
            "status",
            vars(args),
            connected=is_connected(token),
            currentListId=str(token.get("currentListId", "") or ""),
        )
    )
    return 0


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
        token_store.save(token)
        print_snapshot(snapshot("login", vars(args), connected=True))
        return 0
    except Exception as error:
        print_snapshot(snapshot("login", vars(args), error=str(error), ok=False))
        return 1
    finally:
        server.server_close()


def build_parser():
    parser = argparse.ArgumentParser(description="Google Tasks local bridge")
    parser.add_argument("--client-file", default=str(CONFIG_PATH))
    parser.add_argument("--token-file", default=str(TOKEN_PATH))
    parser.add_argument("--mirror-file", default=str(MIRROR_PATH))
    subparsers = parser.add_subparsers(dest="command", required=True)
    subparsers.add_parser("status")
    subparsers.add_parser("login")
    return parser


def main(argv=None):
    args = build_parser().parse_args(argv)
    token_store = TokenStore(args.token_file)
    if args.command == "status":
        return command_status(args, token_store)
    if args.command == "login":
        return command_login(args, token_store)
    print_snapshot(snapshot(args.command, vars(args), ok=False, error="unknown command"))
    return 1


if __name__ == "__main__":
    sys.exit(main())
