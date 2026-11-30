"""Google Tasks CLI: OAuth PKCE, callback state, and token storage."""

import hashlib
import importlib.util
import json
import os
import pathlib
import tempfile
import time
import unittest
from urllib.parse import parse_qs, urlparse

CLI = (
    pathlib.Path(__file__).resolve().parents[1]
    / "scripts"
    / "tasks"
    / "google_tasks_cli.py"
)
SPEC = importlib.util.spec_from_file_location("google_tasks_cli", CLI)
cli = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(cli)


class GoogleTasksOauthTest(unittest.TestCase):
    def test_pkce_challenge_is_s256_of_verifier(self):
        pkce = cli.make_pkce()
        expected = cli.b64url(hashlib.sha256(pkce["verifier"].encode()).digest())
        self.assertEqual(pkce["challenge"], expected)

    def test_auth_url_has_tasks_scope_loopback_redirect_state_and_challenge(self):
        url = cli.build_auth_url(
            "client.apps.googleusercontent.com",
            "http://127.0.0.1:43210/callback",
            "state-123",
            "challenge-abc",
        )
        parsed = urlparse(url)
        query = parse_qs(parsed.query)
        self.assertEqual(parsed.netloc, "accounts.google.com")
        self.assertEqual(parsed.path, "/o/oauth2/v2/auth")
        self.assertEqual(query["scope"], ["https://www.googleapis.com/auth/tasks"])
        self.assertTrue(query["redirect_uri"][0].startswith("http://127.0.0.1:"))
        self.assertEqual(query["state"], ["state-123"])
        self.assertEqual(query["code_challenge"], ["challenge-abc"])
        self.assertEqual(query["code_challenge_method"], ["S256"])

    def test_callback_state_must_match(self):
        self.assertTrue(cli.validate_callback_state("good", "good"))
        self.assertFalse(cli.validate_callback_state("bad", "good"))

    def test_token_store_creates_mode_0600_and_reloads(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "token.json")
            token = {"access_token": "a", "refresh_token": "r"}
            cli.TokenStore(path).save(token)
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            self.assertEqual(cli.TokenStore(path).load(), token)

    def test_refresh_updates_stored_access_token(self):
        token = {"access_token": "old", "refresh_token": "r"}
        calls = []

        def transport(url, data):
            calls.append((url, data))
            return {"access_token": "new", "expires_in": 3600}

        refreshed = cli.refresh_access_token(
            token, "client-id", "client-secret", transport
        )
        self.assertEqual(refreshed["access_token"], "new")
        self.assertEqual(refreshed["refresh_token"], "r")
        self.assertEqual(len(calls), 1)
        self.assertEqual(calls[0][0], "https://oauth2.googleapis.com/token")
        self.assertEqual(calls[0][1]["grant_type"], "refresh_token")

    def test_load_client_unwraps_google_console_installed_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "client.json")
            with open(path, "w", encoding="utf-8") as handle:
                json.dump(
                    {
                        "installed": {
                            "client_id": "desktop.apps.googleusercontent.com",
                            "client_secret": "secret",
                            "project_id": "unused",
                        }
                    },
                    handle,
                )
            self.assertEqual(
                cli.load_client(path),
                ("desktop.apps.googleusercontent.com", "secret"),
            )

    def test_is_connected_uses_refresh_token_when_access_token_expired(self):
        token = {"access_token": "expired", "refresh_token": "r", "expires_at": 1}
        self.assertTrue(cli.is_connected(token))
        self.assertFalse(cli.is_connected({"access_token": "expired", "expires_at": 1}))

    def test_normalize_token_sets_expires_at_from_expires_in(self):
        normalized = cli.normalize_token({"access_token": "a", "expires_in": 3600})
        self.assertIn("expires_at", normalized)
        self.assertGreater(normalized["expires_at"], time.time() + 3500)
        self.assertEqual(normalized["access_token"], "a")


if __name__ == "__main__":
    unittest.main()
