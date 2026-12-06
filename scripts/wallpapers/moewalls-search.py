#!/usr/bin/env python3
"""Keyless MoeWalls video search.

MoeWalls is a WordPress site whose /wp/v2/posts feed is restricted, but its
public search, tag and category pages are readable.  This prints one compact
JSON object per wallpaper so QML can consume it with SplitParser.  Only public
pages and /wp-content/uploads/** are requested; /download* is never touched.
"""

import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://moewalls.com"
UA = "Mozilla/5.0 (X11; Linux x86_64) end4-pC live wallpaper picker"
CACHE = os.path.expanduser("~/.cache/end4-pC/moewalls")
CACHE_TTL = 86400
MAX_RETRIES = 3
_last_fetch = [0.0]


def build_url(query: str, page: int) -> str:
    q = str(query or "").strip()
    n = max(1, int(page or 1))
    page_part = "" if n == 1 else f"page/{n}/"
    if q.startswith("#"):
        tag = urllib.parse.quote(q[1:].strip(), safe="")
        return f"{BASE}/tag/{tag}/{page_part}"
    if not q:
        return f"{BASE}/category/anime/{page_part}"
    encoded = urllib.parse.quote(q, safe="")
    if n == 1:
        return f"{BASE}/?s={encoded}"
    return f"{BASE}/page/{n}/?s={encoded}"


def _full_thumb(url: str) -> str:
    """WordPress also serves sized copies like -thumb-364x205.jpg."""
    return re.sub(r"-\d+x\d+(?=\.(?:jpe?g|png)$)", "", str(url or ""), flags=re.I)


def preview_url(thumb_url: str) -> str:
    match = re.match(
        r"^https://moewalls\.com/wp-content/uploads/(\d{4})/\d{2}/(.+)-thumb(?:-\d+x\d+)?\.(?:jpe?g|png)$",
        str(thumb_url or ""), re.I,
    )
    if not match:
        return ""
    year, name = match.groups()
    return f"{BASE}/wp-content/uploads/preview/{year}/{name}-preview.webm"


def _abs_url(url: str) -> str:
    url = str(url or "").strip()
    if not url:
        return ""
    if url.startswith("//"):
        return "https:" + url
    if url.startswith("/"):
        return BASE + url
    return url


def parse_detail(html: str) -> dict:
    text = str(html or "")
    video = ""
    source = ""
    source_match = re.search(
        r'<source\b[^>]*\bsrc=["\']([^"\']+\.(?:webm|mp4)[^"\']*)["\']', text, re.I)
    if source_match:
        video = _abs_url(source_match.group(1))
    link_match = re.search(
        r'<a\b[^>]*\bhref=["\']([^"\']+)["\'][^>]*>\s*Source\s*</a>', text, re.I)
    if link_match:
        candidate = _abs_url(link_match.group(1))
        if candidate.startswith("http") and "moewalls.com" not in urllib.parse.urlparse(candidate).netloc:
            source = candidate
    return {"video": video, "source": source}


def parse_cards(html: str) -> list:
    text = str(html or "")
    cards = []
    seen = set()
    for match in re.finditer(
        r'<a\b[^>]*\bhref=["\']([^"\']+-live-wallpaper/)["\'][^>]*>(.*?)</a>',
        text, re.I | re.S,
    ):
        url = _abs_url(match.group(1))
        if url in seen:
            continue
        seen.add(url)
        body = match.group(2)
        thumb = ""
        srcset = re.search(r'\bsrcset=["\']([^"\']+)["\']', body, re.I)
        best_width = -1
        if srcset:
            for entry in srcset.group(1).split(","):
                parts = entry.strip().split()
                if not parts:
                    continue
                candidate = _full_thumb(_abs_url(parts[0]))
                if not re.search(r"-thumb\.(?:jpe?g|png)$", candidate):
                    continue
                width = int(parts[1][:-1]) if len(parts) > 1 and parts[1].endswith("w") and parts[1][:-1].isdigit() else 0
                if width > best_width:
                    best_width = width
                    thumb = candidate
        if not thumb:
            src = re.search(r'\bsrc=["\']([^"\']+-thumb(?:-\d+x\d+)?\.(?:jpe?g|png))["\']', body, re.I)
            if src:
                thumb = _full_thumb(_abs_url(src.group(1)))
        slug = urllib.parse.urlparse(url).path.rstrip("/").split("/")[-1]
        title = re.sub(r"-live-wallpaper$", "", slug).replace("-", " ").strip()
        cards.append({
            "id": hashlib.md5(url.encode()).hexdigest()[:12],
            "thumb": thumb,
            "video": preview_url(thumb),
            "title": title,
            "url": url,
            "source": "",
        })
    return cards


def fetch_text(url: str) -> str:
    os.makedirs(CACHE, exist_ok=True)
    cache_file = os.path.join(CACHE, hashlib.md5(url.encode()).hexdigest() + ".html")
    if os.path.exists(cache_file) and time.time() - os.path.getmtime(cache_file) < CACHE_TTL:
        with open(cache_file, "r", encoding="utf-8", errors="replace") as handle:
            return handle.read()
    delay = _last_fetch[0] + 1.0 - time.monotonic()
    if delay > 0:
        time.sleep(delay)
    request = urllib.request.Request(url, headers={
        "User-Agent": UA,
        "Referer": BASE + "/",
    })
    for attempt in range(MAX_RETRIES):
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                body = response.read().decode("utf-8", "replace")
            _last_fetch[0] = time.monotonic()
            with open(cache_file, "w", encoding="utf-8") as handle:
                handle.write(body)
            return body
        except urllib.error.HTTPError as error:
            if error.code not in (429, 500, 502, 503, 504) or attempt == MAX_RETRIES - 1:
                raise
            time.sleep(2 ** attempt)
        except urllib.error.URLError:
            if attempt == MAX_RETRIES - 1:
                raise
            time.sleep(2 ** attempt)
    return ""


def preview_available(url: str) -> bool:
    if not url:
        return False
    delay = _last_fetch[0] + 1.0 - time.monotonic()
    if delay > 0:
        time.sleep(delay)
    request = urllib.request.Request(url, headers={"User-Agent": UA, "Referer": BASE + "/"}, method="GET")
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            ok = 200 <= response.status < 400
    except (urllib.error.HTTPError, urllib.error.URLError, OSError):
        ok = False
    _last_fetch[0] = time.monotonic()
    return ok


def main(argv: list) -> int:
    query = argv[1] if len(argv) > 1 else ""
    page = int(argv[2]) if len(argv) > 2 else 1
    try:
        html = fetch_text(build_url(query, page))
    except (urllib.error.URLError, OSError, ValueError) as error:
        print(f"moewalls-search: {error}", file=sys.stderr)
        return 1
    cards = parse_cards(html)
    for card in cards:
        if not card["video"] or not preview_available(card["video"]):
            try:
                detail = parse_detail(fetch_text(card["url"]))
            except (urllib.error.URLError, OSError):
                detail = {"video": "", "source": ""}
            if detail["video"]:
                card["video"] = detail["video"]
            card["source"] = detail["source"]
        print(json.dumps(card, separators=(",", ":")), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
