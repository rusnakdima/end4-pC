"""upload_for_search.py: the host fallback chain must never lose a snip URL.

The Google Lens action uploads the crop to a public host first. Hosts die
(uguu.se stopped resolving) so the helper walks a table and keeps the first
usable URL; these tests fake the HTTP layer to prove the walk, the parsing
and the give-up path without touching the network.
"""

import importlib.util
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "scripts/images/upload_for_search.py"

spec = importlib.util.spec_from_file_location("upload_for_search", HELPER)
upload_for_search = importlib.util.module_from_spec(spec)
spec.loader.exec_module(upload_for_search)


def host(name, parse):
    return {
        "name": name,
        "endpoint": "https://" + name + ".example/upload",
        "fields": {},
        "file_field": "files[]",
        "parse": parse,
    }


class UploadForSearchTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.mkdtemp()
        self.image = Path(directory) / "snip.png"
        self.image.write_bytes(b"\x89PNG fake image")

    def fake_post(self, responses):
        def post(endpoint, path, fields, file_field):
            answer = responses[endpoint]
            if isinstance(answer, Exception):
                raise answer
            return answer

        return post

    def run_upload(self, hosts, responses):
        original = upload_for_search._post
        upload_for_search._post = self.fake_post(responses)
        try:
            return upload_for_search.upload(self.image, hosts)
        finally:
            upload_for_search._post = original

    def test_first_working_host_wins(self):
        hosts = [
            host("dead", upload_for_search._first_file_url),
            host("alive", upload_for_search._first_file_url),
        ]
        url = self.run_upload(
            hosts,
            {
                "https://dead.example/upload": OSError("no such host"),
                "https://alive.example/upload": '{"files":[{"url":"https://qu.ax/abc"}]}',
            },
        )
        self.assertEqual(url, "https://qu.ax/abc")

    def test_every_host_failing_returns_empty(self):
        hosts = [host("dead", upload_for_search._first_file_url)]
        url = self.run_upload(
            hosts, {"https://dead.example/upload": OSError("no such host")}
        )
        self.assertEqual(url, "")

    def test_a_host_without_a_file_url_is_skipped(self):
        hosts = [
            host("broken", upload_for_search._first_file_url),
            host("alive", upload_for_search._first_file_url),
        ]
        url = self.run_upload(
            hosts,
            {
                "https://broken.example/upload": '{"success":false}',
                "https://alive.example/upload": '{"files":[{"url":"https://qu.ax/abc"}]}',
            },
        )
        self.assertEqual(url, "https://qu.ax/abc")

    def test_plain_text_host_answer_is_trimmed(self):
        hosts = [host("catbox", upload_for_search._plain_url)]
        url = self.run_upload(
            hosts, {"https://catbox.example/upload": "https://files.catbox.moe/x.png\n"}
        )
        self.assertEqual(url, "https://files.catbox.moe/x.png")

    def test_non_https_answer_is_rejected(self):
        hosts = [host("catbox", upload_for_search._plain_url)]
        url = self.run_upload(
            hosts, {"https://catbox.example/upload": "upload rejected"}
        )
        self.assertEqual(url, "")

    def test_host_table_entries_are_complete_and_https(self):
        for entry in upload_for_search.HOSTS:
            for key in ("name", "endpoint", "fields", "file_field", "parse"):
                self.assertIn(key, entry, entry.get("name"))
            self.assertTrue(entry["endpoint"].startswith("https://"), entry["name"])

    def test_missing_image_is_an_argument_error(self):
        self.assertEqual(upload_for_search.main(["upload_for_search.py", "/no/such.png"]), 2)


if __name__ == "__main__":
    unittest.main()
