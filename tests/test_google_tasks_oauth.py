"""Google Tasks CLI: OAuth PKCE, callback state, and token storage."""

import hashlib
import importlib.util
import os
import pathlib
import tempfile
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


if __name__ == "__main__":
    unittest.main()
