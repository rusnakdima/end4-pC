# Live walls — MoeWalls online video source — short design

Date: 2026-12-06

## Intent

The wallpaper picker's "Live walls" tab currently only points the local grid at a
video folder. The user wants an internet source with live wallpaper videos that
can be searched by tag or name, the way the image sources (Wallhaven, Unsplash,
Pexels) are searched, plus fixed hover/arrow-navigation playback: a highlighted
clip should actually play in its cell, including when it came from a search
result, without stacking video decoders or leaving one running.

## Goals

- Live walls offers a source choice: the existing local folder and a new
  **MoeWalls** online source, searchable by tag/name with pagination.
- Results show poster, title and attribution; hovering or arrow-navigating plays
  only the highlighted clip in its cell; leaving the cell, changing selection,
  or closing the picker stops it.
- Enter/click downloads the clip into the configured live-walls folder, converts
  WebM to MP4 when needed, and applies it as the live wallpaper through the
  existing `Wallpapers.select()` path.
- No API keys, no third-party Python packages.

## Non-goals

- No changes to the existing image providers or their search fields.
- No other online sites in this pass: Coverr, Mixkit, Pexels, Pixabay, Videezy,
  Vimeo and Videvo forbid bots/scraping in their terms; Openverse has no video
  endpoint; MotionBGs is now JS-only with no published terms. Wikimedia Commons
  and Internet Archive are legitimate keyless alternatives but are a different
  content kind and stay a later decision.
- No background index, no bulk download, no mirroring of MoeWalls content.
- No change to `Wallpapers`/`LiveWallpaper` apply semantics.

## Constraints

- MoeWalls `robots.txt` allows search/tag/category pages and
  `/wp-content/uploads/**`; it disallows `/download*`, `/wp-admin/`,
  `/readme.html`, `/license.txt`. We only request allowed paths.
- `https://moewalls.com/wp-json/wp/v2/posts` now returns HTTP 403
  (`rest_forbidden`), so the old WordPress-feed approach is unusable. Standard
  HTML pages work: `/?s=<query>`, `/page/<n>/?s=<query>`, `/tag/<tag>/` and
  `/category/<category>/` (200 with a browser User-Agent).
- A detail page exposes `<video><source src="/wp-content/uploads/preview/<YYYY>/<name>-preview.webm">`.
  Verified: 206 `video/webm` with a browser UA and a MoeWalls referer. Derive
  that URL from the card's `-thumb` image (`uploads/YYYY/MM/<name>-thumb.jpg`
  → `uploads/preview/YYYY/<name>-preview.webm`), with a detail-page fetch as
  fallback when the derived URL 404s.
- Content is free for **personal, non-commercial** use under MoeWalls' terms;
  their FAQ asks for artist credit where known. The result cell shows the title,
  a MoeWalls link and the source link parsed from the detail page when present.
- Throttle to ~1 request/s, cache fetched pages for 24 h under the existing
  generic cache directory, cap pagination, and send a descriptive User-Agent.
  Never bulk-fetch every page.
- Follow the existing streaming convention: a Python script prints one compact
  JSON object per line, consumed by a QML `Process` with `SplitParser`
  (`scripts/wallpapers/stream-wallpapers.py`). This repo's tests prefer
  `python3 -m unittest` (pytest is unavailable).

## Approaches

1. **Python page parser + NDJSON service + dedicated video grid (chosen).**
   Keeps the site-specific parsing in Python where it can be unit-tested, and
   leaves the existing image providers untouched. Cost: one more grid/service
   pair in the picker.
2. **Extend `OnlineWallpapers` / `OnlineWallpaperGrid` with video flags.** Fewer
   new files, but both are built around image-only assumptions (`full` URL,
   extension inference, no attribution/license fields); the video rules would
   be threaded through every provider branch.
3. **curl + jq inside the QML Process.** No Python file, but HTML parsing in
   shell/jq is brittle and hard to test, and there is no clean place for
   caching/backoff.

## Decisions

### Python parser

- New `scripts/wallpapers/moewalls-search.py <query> <page>`.
- URL: `/page/<n>/?s=<query>` for a non-empty query; `/tag/<query>/` when the
  query is used as a tag (UI offers "name"/"tag" via a plain `<query>`
  prefixed with `#`); otherwise `/category/anime/` then later pages.
- Parse `urllib.request` response with stdlib `html.parser`/regexes: card
  anchors ending in `-live-wallpaper/`, the `-thumb-*.jpg` source, title from
  the permalink slug, year/month from the thumb path. Emit NDJSON:
  `{id, thumb, video, title, url, source, page, hasMore}`.
- One detail-page request per card only when the derived preview URL fails;
  parse the `<source>` element and the "Source" link there.
- Cache raw pages with a 24 h TTL in `~/.cache/end4-pC/moewalls/`; back off on
  429/5xx; descriptive `User-Agent`.

### Service and picker UI

- New `services/MoeWalls.qml` singleton: `query`, `page`, `results`, `loading`,
  `error`, `hasMore`; `fetch()`, `nextPage()`, `prevPage()`; `Process` +
  `SplitParser` feeding `results`; `fetched()`/`fetchError()` signals mirroring
  `OnlineWallpapers`.
- New `modules/ii/wallpaperSelector/MoeWallsGrid.qml`: poster grid with title,
  attribution line, hover MouseArea and `moveSelection`/`activateCurrent` for
  the picker's keyboard delegation. A single `WallpaperMedia` surface is the
  active cell's player: `useProxy: false`, `showStill: true`, `allowLive: true`,
  `playing` only for the current cell while the picker is open. `Component.onDestruction`
  and every selection/model change clear it. No desktop preview is started for
  a remote clip while it is merely highlighted.
- `WallpaperSelectorContent.qml`: add a "MoeWalls" entry to the source combo
  and a "MoeWalls" pill beside "Live walls" in `quickDirs` that sets
  `root.source = "moewalls"`; add a gridLoader branch; add the search field
  branch (debounced, `onAccepted: MoeWalls.fetch()`, arrow keys reserved for
  grid navigation); keep all existing sources as-is.
- Download/apply: `curl -fL` the preview WebM to the live-walls folder, then
  `ffmpeg -c:v libx264 -pix_fmt yuv420p -movflags +faststart` to an `.mp4`,
  remove the temporary WebM, and call `Wallpapers.select(finalPath)` so the
  existing preview/apply/video-still path runs unchanged. Fail with the
  existing `notify-send` pattern and keep the picker open on failure.

### Resource behavior

- Exactly one in-cell player exists and only its current cell is `playing`.
- Stop on mouse leave, arrow-nav change, search/model change, download start,
  Escape and picker close; no `Video` is constructed for non-current cells.
- Download/apply never starts a second desktop decode: the clip preview is
  in-shell only, and `Wallpapers.select()` owns the desktop player.

## Left to the builder

- Exact `Appearance` tokens for the poster, title and attribution line.
- Cache TTL and max page count within the constraints above (recommended: 24 h
  and 5 pages).
- Whether the "name"/"tag" distinction is a single field with `#` prefix
  (recommended) or two fields.
- Tests: a stdlib `unittest` file pinning URL construction, card extraction and
  preview-URL derivation; extend `tests/shell-tests/tst_online_wallpapers.qml`
  with the MoeWalls service contract; run `tests/qml-compile-check.sh` and the
  targeted Python/shell suites.
- Translation strings for the new source, the "MoeWalls" pill, "Search MoeWalls"
  and the attribution label; re-check the English key pin.

## Approval

Pending user approval.
