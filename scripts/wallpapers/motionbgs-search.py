#!/usr/bin/env python3
"""Keyless MotionBGs live-wallpaper search.

MotionBGs serves public HTML pages for the catalog, tag feeds, search results,
and detail pages.  This prints one compact JSON meta line followed by one JSON
card per line so QML can consume it with SplitParser.  Only public pages,
thumbnails, preview MP4s, and /dl/<quality>/<id> endpoints are requested;
/ajax/*, /admin/*, and /a2/* (disallowed by robots.txt) are never touched.
"""

import hashlib
import html as html_lib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

BASE = "https://motionbgs.com"
UA = "Mozilla/5.0 (X11; Linux x86_64) end4-pC live wallpaper picker"
CACHE = os.path.expanduser("~/.cache/end4-pC/motionbgs")
CACHE_TTL = 86400
MAX_RETRIES = 3
_last_fetch = [0.0]

_TIER_RANK = {
    "8k": 8000,
    "4k": 4000,
    "uhd": 4000,
    "2k": 2560,
    "qhd": 2560,
    "1440p": 2560,
    "hd": 1920,
    "fhd": 1920,
    "1080p": 1920,
    "720p": 1280,
}


def build_url(query: str, page: int, category: str = "") -> str:
    q = str(query or "").strip()
    n = max(1, int(page or 1))
    if q.startswith("#"):
        tag = urllib.parse.quote(q[1:].strip().lower(), safe="")
        return f"{BASE}/tag:{tag}/" if n == 1 else f"{BASE}/tag:{tag}/{n}/"
    if not q:
        cat = str(category or "").strip().strip("/").lower()
        if cat:
            if cat.startswith("tag:"):
                tag = urllib.parse.quote(cat[4:].strip(), safe="")
                return f"{BASE}/tag:{tag}/" if n == 1 else f"{BASE}/tag:{tag}/{n}/"
            slug = urllib.parse.quote(cat, safe="")
            return f"{BASE}/{slug}/" if n == 1 else f"{BASE}/{slug}/{n}/"
        return f"{BASE}/" if n == 1 else f"{BASE}/{n}/"
    encoded = urllib.parse.quote_plus(q)
    if n == 1:
        return f"{BASE}/search?q={encoded}"
    return f"{BASE}/search?q={encoded}&page={n}"


def _abs_url(url: str) -> str:
    url = str(url or "").strip()
    if not url:
        return ""
    if url.startswith("//"):
        return "https:" + url
    if url.startswith("/"):
        return BASE + url
    return url


def _extract_attr(tag: str, name: str) -> str:
    match = re.search(
        rf'\b{re.escape(name)}\s*=\s*(?:"([^"]*)"|\'([^\']*)\'|([^\s"\'=<>`]+))',
        tag, re.I,
    )
    if not match:
        return ""
    return html_lib.unescape(match.group(1) or match.group(2) or match.group(3) or "").strip()


def _media_info(thumb_url: str) -> tuple[str, str]:
    """Return (media_id, slug) from a MotionBGs thumbnail URL."""
    path = urllib.parse.urlparse(str(thumb_url or "")).path
    match = re.search(r"/media/(\d+)/([^/]+?)(?:\.\d+x\d+)?\.(?:jpe?g|png|webp)$", path, re.I)
    if not match:
        return "", ""
    return match.group(1), match.group(2)


def preview_url(thumb_url: str) -> str:
    media_id, slug = _media_info(thumb_url)
    if not media_id or not slug:
        return ""
    return f"{BASE}/media/{media_id}/{slug}.960x540.mp4"


def _quality_rank(tier: str, width: int, height: int) -> tuple[int, int]:
    area = max(0, width) * max(0, height)
    tier_score = _TIER_RANK.get(str(tier or "").lower(), 0)
    return (area, tier_score)


def parse_detail(html: str) -> dict:
    """Extract preview MP4 and all download options ordered max quality -> lowest."""
    text = str(html or "")
    video = ""
    source_match = re.search(r'<source\b([^>]*\bsrc=[^>]+)>', text, re.I)
    if source_match:
        src = _extract_attr(source_match.group(0), "src")
        if re.search(r"\.(?:mp4|webm)(?:[?#]|$)", src, re.I):
            video = _abs_url(src)
    if not video:
        meta_match = re.search(
            r'content\s*=\s*["\']?(https?://motionbgs\.com/media/\d+/[^"\'\s>]+\.(?:mp4|webm))',
            text, re.I,
        )
        if meta_match:
            video = meta_match.group(1)

    dl_scope_match = re.search(
        r'<div\b[^>]*class\s*=\s*["\']?[^"\'>]*\bdownload\b[^"\'>]*["\']?[^>]*>(.*?)</div>\s*</div>\s*<h',
        text, re.I | re.S,
    )
    scope = dl_scope_match.group(1) if dl_scope_match else text

    downloads = []
    seen = set()
    for match in re.finditer(r'<a\b([^>]*\bhref\s*=\s*["\']?/dl/[^"\'\s>]+["\']?[^>]*)>(.*?)</a>', scope, re.I | re.S):
        attrs, body = match.group(1), match.group(2)
        href = _abs_url(_extract_attr(f"<a {attrs}>", "href"))
        if not href or href in seen:
            continue
        seen.add(href)
        path_match = re.search(r"/dl/([^/]+)/(\d+)", href, re.I)
        tier = path_match.group(1).lower() if path_match else ""
        plain = html_lib.unescape(re.sub(r"<[^>]+>", " ", body))
        res_match = re.search(r"\b(\d{3,4})\s*x\s*(\d{3,4})\b", plain, re.I)
        width = int(res_match.group(1)) if res_match else 0
        height = int(res_match.group(2)) if res_match else 0
        size_match = re.search(r"\(([^)]+)\)", plain)
        size = size_match.group(1).strip() if size_match else ""
        label = tier.upper() if tier else (f"{width}x{height}" if width and height else "Video")
        if width and height and label and f"{width}x{height}" not in label:
            display_label = f"{label} ({width}x{height})"
        else:
            display_label = label
        downloads.append({
            "url": href,
            "tier": tier,
            "label": display_label,
            "width": width,
            "height": height,
            "size": size,
            "_rank": _quality_rank(tier, width, height),
        })

    downloads.sort(key=lambda entry: entry["_rank"], reverse=True)
    cleaned = [
        {k: v for k, v in entry.items() if k != "_rank"}
        for entry in downloads
    ]
    return {"video": video, "downloads": cleaned, "source": ""}


def parse_has_more(html: str, page: int = 1) -> bool:
    """MotionBGs exposes Previous/Next links rather than a last page number."""
    text = str(html or "")
    pag = re.search(r'<section\b[^>]*class\s*=\s*["\']?[^"\'>]*\bpag\b[^>]*>(.*?)</section>', text, re.I | re.S)
    if pag:
        return bool(re.search(r'>\s*Next\b', pag.group(1), re.I))
    next_num = max(1, int(page or 1)) + 1
    if re.search(rf'class\s*=\s*["\']?[^"\'>]*link--arrowed[^>]*href\s*=\s*["\']?/{next_num}/', text, re.I):
        return True
    return False


def parse_cards(html: str) -> list:
    text = str(html or "")
    cards = []
    seen = set()
    # Restrict to the main grid container when present so footer/nav links are skipped.
    tmb_match = re.search(r'<div\b[^>]*class\s*=\s*["\']?[^"\'>]*\btmb\b[^>]*>(.*?)</div>', text, re.I | re.S)
    scope = tmb_match.group(1) if tmb_match else text

    for match in re.finditer(r'<a\b([^>]+)>(.*?)</a>', scope, re.I | re.S):
        attrs, body = match.group(1), match.group(2)
        href = _abs_url(_extract_attr(f"<a {attrs}>", "href"))
        if not href or href in seen:
            continue
        parsed_url = urllib.parse.urlparse(href)
        path = parsed_url.path.strip("/")
        if not path or "/" in path or path.startswith(("tag:", "page", "search", "dl", "media", "static")):
            continue
        # Require a MotionBGs wallpaper thumbnail inside the anchor.
        thumb = ""
        best_width = 0
        for src_tag in re.findall(r"<source\b[^>]*>", body, re.I):
            src_type = _extract_attr(src_tag, "type").lower()
            if src_type and src_type != "image/jpeg":
                continue
            srcset = _extract_attr(src_tag, "srcset")
            if not srcset:
                continue
            candidate = _abs_url(srcset.split()[0])
            if not re.search(r"/i/c/\d+x\d+/media/\d+/.+\.(?:jpe?g|png)$", candidate, re.I):
                continue
            w_match = re.search(r"/i/c/(\d+)x\d+/", candidate)
            width = int(w_match.group(1)) if w_match else 0
            if width >= best_width:
                best_width = width
                thumb = candidate
        if not thumb:
            img_match = re.search(r"<img\b[^>]*>", body, re.I)
            if img_match:
                candidate = _abs_url(_extract_attr(img_match.group(0), "src"))
                if re.search(r"/media/\d+/.+\.(?:jpe?g|png|webp)$", candidate, re.I):
                    thumb = candidate
        if not thumb:
            continue

        seen.add(href)
        title_match = re.search(r'<span\b[^>]*class\s*=\s*["\']?[^"\'>]*\bttl\b[^>]*>(.*?)</span>', body, re.I | re.S)
        if title_match:
            title = html_lib.unescape(re.sub(r"<[^>]+>", "", title_match.group(1))).strip()
        else:
            title = re.sub(r"\s+live wallpaper$", "", _extract_attr(f"<a {attrs}>", "title"), flags=re.I).strip()
        if not title:
            title = path.replace("-", " ").strip()

        badge_match = re.search(r'<span\b[^>]*class\s*=\s*["\']?[^"\'>]*\bfrm\b[^>]*>(.*?)</span>', body, re.I | re.S)
        quality = html_lib.unescape(re.sub(r"<[^>]+>", "", badge_match.group(1))).strip() if badge_match else ""

        media_id, _ = _media_info(thumb)
        cards.append({
            "id": media_id or hashlib.md5(href.encode()).hexdigest()[:12],
            "thumb": thumb,
            "video": preview_url(thumb),
            "title": title,
            "quality": quality,
            "url": href,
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


def main(argv: list) -> int:
    if len(argv) > 2 and argv[1] == "--detail":
        try:
            html = fetch_text(_abs_url(argv[2]))
        except (urllib.error.URLError, OSError, ValueError) as error:
            print(f"motionbgs-search: {error}", file=sys.stderr)
            return 1
        print(json.dumps(parse_detail(html), separators=(",", ":")), flush=True)
        return 0

    query = argv[1] if len(argv) > 1 else ""
    page = max(1, int(argv[2]) if len(argv) > 2 else 1)
    category = argv[3] if len(argv) > 3 else ""
    try:
        html = fetch_text(build_url(query, page, category))
    except (urllib.error.URLError, OSError, ValueError) as error:
        print(f"motionbgs-search: {error}", file=sys.stderr)
        return 1
    print(json.dumps(
        {"meta": {"page": page, "hasMore": parse_has_more(html, page)}},
        separators=(",", ":"),
    ), flush=True)
    for card in parse_cards(html):
        print(json.dumps(card, separators=(",", ":")), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
