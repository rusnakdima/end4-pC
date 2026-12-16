#!/usr/bin/env python3
"""Upload an image to a public host and print its URL.

Google Lens' uploadbyurl endpoint takes a public image URL and fetches the
image itself, so a screen snip has to live somewhere Google can reach before
it can be searched. Hosts disappear without notice (uguu.se stopped
resolving in 2026 and the search silently opened an empty URL), so several
are tried in order and the first usable URL wins.

Usage: upload_for_search.py IMAGE
Prints the public URL on success; exits nonzero when every host failed.
"""

from __future__ import annotations

import json
import mimetypes
import sys
import urllib.request
import uuid
from pathlib import Path

TIMEOUT_SECONDS = 30
USER_AGENT = "end4-pC image search"


def _multipart_body(path: Path, fields: dict[str, str], file_field: str):
    boundary = "----end4pc" + uuid.uuid4().hex
    content_type = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
    parts: list[bytes] = []
    for name, value in fields.items():
        parts.append(
            (
                f'--{boundary}\r\n'
                f'Content-Disposition: form-data; name="{name}"\r\n\r\n'
                f"{value}\r\n"
            ).encode()
        )
    parts.append(
        (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="{file_field}"; filename="{path.name}"\r\n'
            f"Content-Type: {content_type}\r\n\r\n"
        ).encode()
    )
    parts.append(path.read_bytes())
    parts.append(f"\r\n--{boundary}--\r\n".encode())
    return b"".join(parts), f"multipart/form-data; boundary={boundary}"


def _post(endpoint: str, path: Path, fields: dict[str, str], file_field: str) -> str:
    body, content_type = _multipart_body(path, fields, file_field)
    request = urllib.request.Request(
        endpoint,
        data=body,
        headers={"Content-Type": content_type, "User-Agent": USER_AGENT},
    )
    with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
        return response.read().decode("utf-8", "replace")


def _plain_url(text: str) -> str:
    return text.strip()


def _first_file_url(text: str) -> str:
    files = json.loads(text).get("files") or []
    return str(files[0].get("url", "")) if files else ""


# Each host: endpoint, extra form fields, the file field it expects, and how
# to read its answer. The order is the fallback order. Only hosts that serve
# the raw image bytes belong here: a viewer page (tmpfiles, qu.ax) gives the
# search engine HTML instead of a picture.
HOSTS = (
    {
        "name": "pomf2",
        "endpoint": "https://pomf2.lain.la/upload.php",
        "fields": {},
        "file_field": "files[]",
        "parse": _first_file_url,
    },
    {
        "name": "catbox",
        "endpoint": "https://catbox.moe/user/api.php",
        "fields": {"reqtype": "fileupload"},
        "file_field": "fileToUpload",
        "parse": _plain_url,
    },
    {
        "name": "uguu",
        "endpoint": "https://uguu.se/upload",
        "fields": {},
        "file_field": "files[]",
        "parse": _first_file_url,
    },
)


def upload(path: Path, hosts=HOSTS) -> str:
    """Return the first public URL one of the hosts gives back, else ""."""
    for host in hosts:
        try:
            url = host["parse"](
                _post(host["endpoint"], path, host["fields"], host["file_field"])
            )
        except Exception as error:  # one dead host must not stop the search
            print(f"upload-for-search: {host['name']}: {error}", file=sys.stderr)
            continue
        if url.startswith("https://"):
            return url
        print(f"upload-for-search: {host['name']} returned no URL", file=sys.stderr)
    return ""


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: upload_for_search.py IMAGE", file=sys.stderr)
        return 2
    path = Path(argv[1])
    if not path.is_file():
        print(f"upload-for-search: no such image: {path}", file=sys.stderr)
        return 2
    url = upload(path)
    if not url:
        print("upload-for-search: every image host failed", file=sys.stderr)
        return 1
    print(url)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
