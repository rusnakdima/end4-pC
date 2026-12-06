# Live walls — MoeWalls online video source Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a keyless, searchable MoeWalls live-video source to the wallpaper picker's Live walls tab, with hover/arrow playback that cleans up after itself, then download-and-apply.

**Architecture:** A stdlib Python parser turns MoeWalls HTML search/tag/pagination pages into NDJSON; a new QML singleton consumes it; a dedicated grid shows posters and uses one `WallpaperMedia` for the current cell; the picker wires the source, search field and download/apply into existing `Wallpapers.select()`.

**Tech Stack:** Python 3 stdlib (`urllib.request`, `html.parser`, `re`, `json`), QML/QtQuick + Quickshell singletons, `python3 -m unittest`, hosted QML `TestCase`.

**Spec:** `docs/superpowers/specs/2026-12-06-live-walls-moewalls-design.md`

## Global Constraints

- No API keys, no third-party Python packages, no scraping of Coverr/Mixkit/Pexels/Pixabay/Videezy/Vimeo/Videvo; no `/download*` requests to MoeWalls.
- Only request MoeWalls search/tag/category pages, detail pages and `/wp-content/uploads/**`; browser-style descriptive User-Agent; ~1 request/s; 24 h page cache; max 5 pages.
- Content is personal, non-commercial use; show title, MoeWalls post link and "MoeWalls" attribution, plus the "Source" link when a detail page supplies one.
- Result shape from the parser: `{id, thumb, video, title, url, source}` — `video` is a WebM preview URL; `thumb` a remote JPG.
- Apply only through `Wallpapers.select(finalPath)`; no desktop preview while merely highlighting a remote clip.
- Keep all existing image providers and their search fields unchanged.
- Tests run with `python3 -m unittest` (pytest unavailable); QML syntax check via `tests/qml-compile-check.sh`, hosted tests via `tests/run-shell-tests.sh`.

## Review Focus

- **Empty search / no results:** a query matching nothing must show the existing empty state, not a dead grid — pinned by `test_no_cards_produces_empty_results` (Task 1) and the service's empty `results` assertion (Task 2).
- **Missing/stale preview URL:** a derived WebM that 404s must fall back to the detail page's `<source>` rather than playing nothing — pinned by `test_preview_url_falls_back_to_detail` (Task 1).
- **Decoder leak:** only one cell may play and it must stop on leave/close/model change — pinned by the static wiring test (Task 3) and `test_...preview_...` assertions in `tests/test_wallpaper_preview_live.py` (Task 3).
- **Keyboard navigation in search field:** arrows must still move grid selection after typing a query — pinned by the picker wiring test (Task 4).
- **Non-MP4 download:** WebM previews must be transcoded before apply, and a failed curl/ffmpeg must not apply a partial file — pinned by `test_download_transcodes_webm_before_apply` (Task 4).

---

### Task 1: MoeWalls Python parser

**Files:**
- Create: `scripts/wallpapers/moewalls-search.py`
- Test: `tests/test_moewalls_search.py`

**Interfaces:**
- Produces: `build_url(query: str, page: int) -> str`, `parse_cards(html: str) -> list[dict]`, `preview_url(thumb_url: str) -> str`, `parse_detail(html: str) -> dict`; CLI `python3 moewalls-search.py <query> <page>` prints one compact JSON object per result line.
- Consumes: nothing.

- [ ] **Step 1: Write the failing tests**

Load the hyphenated script with `importlib.util.spec_from_file_location("moewalls_search", ROOT / "scripts/wallpapers/moewalls-search.py")` in the test module, then bind `build_url`, `parse_cards`, `preview_url` and `parse_detail` from it.

```python
def test_build_url_encodes_name_and_tag():
    assert build_url("cyberpunk city", 2) == "https://moewalls.com/page/2/?s=cyberpunk%20city"
    assert build_url("#anime", 1) == "https://moewalls.com/tag/anime/"


def test_build_url_defaults_to_anime_category():
    assert build_url("", 1) == "https://moewalls.com/category/anime/"


def test_parse_cards_extracts_title_thumb_and_preview():
    html = ('<a href="https://moewalls.com/anime/sample-live-wallpaper/">'
            '<img src="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb-364x205.jpg" '
            'srcset="https://moewalls.com/wp-content/uploads/2026/10/sample-thumb.jpg 1920w"></a>')
    cards = parse_cards(html)
    assert len(cards) == 1
    assert cards[0]["title"] == "sample"
    assert cards[0]["url"] == "https://moewalls.com/anime/sample-live-wallpaper/"
    assert cards[0]["video"] == "https://moewalls.com/wp-content/uploads/preview/2026/sample-preview.webm"


def test_no_cards_produces_empty_results():
    assert parse_cards("<html><body>No wallpapers found</body></html>") == []


def test_preview_url_falls_back_to_detail():
    detail = ('<video><source src="/wp-content/uploads/preview/2026/other-preview.webm" '
              'type="video/mp4" /></video>'
              '<a href="https://www.pixiv.net/artworks/123">Source</a>')
    assert parse_detail(detail) == {
        "video": "https://moewalls.com/wp-content/uploads/preview/2026/other-preview.webm",
        "source": "https://www.pixiv.net/artworks/123",
    }
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python3 -m unittest tests.test_moewalls_search -v`
Expected: import/module failure for `scripts.wallpapers.moewalls-search` (module not written yet).

- [ ] **Step 3: Implement the parser**

Write `scripts/wallpapers/moewalls-search.py`: `urllib.request.Request` with a descriptive User-Agent and a MoeWalls referer; `build_url` as asserted; `parse_cards` matches anchors ending `-live-wallpaper/` and the largest `-thumb` JPG in the anchor (`srcset` 1920w preferred over `-364x205`), dedupes by URL, derives `video` with `preview_url` and sets `source: ""`; `preview_url` rewrites `/wp-content/uploads/<YYYY>/<MM>/<base>-thumb.<ext>` to `/wp-content/uploads/preview/<YYYY>/<base>-preview.webm`; `parse_detail` returns the absolute `<source src>` and the first external `Source` link; CLI fetches `build_url(query, page)` and prints `json.dumps(card, separators=(",", ":"))` per line, fetching the detail page only for cards whose derived preview returns non-200. Cache raw page bodies under `~/.cache/end4-pC/moewalls/` with a 24 h TTL; sleep ~1 s between requests; back off on 429/5xx.

- [ ] **Step 4: Run the tests and verify they pass**

Run: `python3 -m unittest tests.test_moewalls_search -v`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add scripts/wallpapers/moewalls-search.py tests/test_moewalls_search.py
git commit -m "feat(wallpapers): parse MoeWalls search pages without API keys"
```

### Task 2: MoeWalls QML service

**Files:**
- Create: `services/MoeWalls.qml`
- Test: `tests/shell-tests/tst_moewalls.qml`

**Interfaces:**
- Consumes: `scripts/wallpapers/moewalls-search.py <query> <page>` NDJSON lines (Task 1), `Directories.scriptPath`.
- Produces: singleton `MoeWalls` with `query: string`, `page: int`, `results: array`, `loading: bool`, `error: string`, `hasMore: bool`, `fetch()`, `nextPage()`, `prevPage()`, signals `fetched()`, `fetchError(string message)`; result items `{id, thumb, video, title, url, source}`.

- [ ] **Step 1: Write the failing hosted test**

```qml
TestCase {
    id: testCase
    name: "MoeWalls"
    when: true

    function test_the_service_defaults() {
        compare(MoeWalls.query, "");
        compare(MoeWalls.page, 1);
        compare(MoeWalls.results.length, 0);
        compare(MoeWalls.loading, false);
        compare(MoeWalls.error, "");
    }

    function test_paging_guards() {
        MoeWalls.page = 3;
        MoeWalls.prevPage();
        compare(MoeWalls.page, 2);
        MoeWalls.page = 5;
        MoeWalls.nextPage();
        compare(MoeWalls.page, 5);
    }
}
```

- [ ] **Step 2: Run the test and verify it fails**

Run: `QUICKSHELL_TEST_FILES=tst_moewalls.qml timeout 45 qs -p tests/shell-tests`
Expected: FAIL (unknown singleton `MoeWalls`).

- [ ] **Step 3: Implement the singleton**

Create `services/MoeWalls.qml` with `pragma Singleton`, the exact properties/methods/signals above, a `Process` whose command is `["python3", `${FileUtils.trimFileProtocol(Directories.scriptPath)}/wallpapers/moewalls-search.py`, root.query, String(root.page)]`, a `SplitParser` that appends each parsed JSON line to `results`, and `onExited` that clears `loading`, sets `error` on non-zero exit, emits `fetched()` on success and `fetchError(message)` otherwise. `fetch()` resets `page = 1`, `results = []`, `hasMore = false`; `nextPage()` is capped at 5 and `prevPage()` at 1; a page with fewer results clears `hasMore`.

- [ ] **Step 4: Run the test and verify it passes**

Run: `QUICKSHELL_TEST_FILES=tst_moewalls.qml timeout 45 qs -p tests/shell-tests`
Expected: PASS with `failed=0`.

- [ ] **Step 5: Commit**

```bash
git add services/MoeWalls.qml tests/shell-tests/tst_moewalls.qml
git commit -m "feat(wallpapers): add MoeWalls search service singleton"
```

### Task 3: MoeWalls grid with one in-cell player

**Files:**
- Create: `modules/ii/wallpaperSelector/MoeWallsGrid.qml`
- Modify: `tests/test_wallpaper_preview_live.py`
- Test: `tests/test_moewalls_grid.py` (new static wiring test)

**Interfaces:**
- Consumes: `MoeWalls.results`, `MoeWalls.nextPage()`, `WallpaperMedia` (`source`, `useProxy`, `showStill`, `allowLive`, `playing`), `Wallpapers.select()`, `Config.options.wallpaperSelector.liveWallpapersPath`, `Directories.videos`.
- Produces: `MoeWallsGrid.qml` with `columns`, `previewCellAspectRatio`, `signal wallpaperSelected(string path)`, `moveSelection(delta) -> void`, `activateCurrent() -> void`.

- [ ] **Step 1: Write the failing static tests**

Set `GRID = ROOT / "modules/ii/wallpaperSelector/MoeWallsGrid.qml"` in the test module.

```python
def test_grid_has_one_player_and_stops_on_leave_and_close():
    text = GRID.read_text()
    assert "WallpaperMedia {" in text
    assert "useProxy: false" in text
    assert "allowLive: true" in text
    assert "playing:" in text
    assert "onDestruction:" in text
    assert text.count("WallpaperMedia {") == 1


def test_download_transcodes_webm_before_apply():
    text = GRID.read_text()
    assert "--prefetch" not in text
    assert "libx264" in text
    assert "Wallpapers.select(" in text
    assert "notify-send" in text
```

- [ ] **Step 2: Run the tests and verify they fail**

Run: `python3 -m unittest tests.test_moewalls_grid -v`
Expected: FAIL (grid file missing).

- [ ] **Step 3: Implement the grid**

Create `MoeWallsGrid.qml` following `OnlineWallpaperGrid.qml`'s grid/delegate structure but with: `StyledGridView` over `MoeWalls.results`, `currentIndex`, `moveSelection`/`activateCurrent`, hover `MouseArea` setting `currentIndex`, poster `Image` from `thumb`, title + attribution line (`MoeWalls` plus `source` link when present), infinite scroll calling `MoeWalls.nextPage()`, and the existing empty/loading states. One `WallpaperMedia` overlay, never inside a delegate: `source` = current item's `video`, `useProxy: false`, `showStill: false`, `allowLive: true`, `playing: root.active && currentIndex >= 0`, no `syncGroup`; clear `playing` on `onExited`, model change, selection change and `Component.onDestruction`. `activateCurrent()` starts a `Process` that `curl -fL`s the WebM into the live-walls folder (`liveWallpapersPath` or `${Directories.videos}/Wallpapers`, `mkdir -p`), runs `ffmpeg -i <webm> -c:v libx264 -pix_fmt yuv420p -movflags +faststart <mp4>`, removes the temporary WebM, then calls `wallpaperSelected(finalPath)`; non-zero exit keeps the picker open and sends the existing failure notification.

- [ ] **Step 4: Run the tests and syntax check and verify they pass**

Run: `python3 -m unittest tests.test_moewalls_grid tests.test_wallpaper_preview_live -v && tests/qml-compile-check.sh`
Expected: PASS; compile check reports no new QML errors.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/wallpaperSelector/MoeWallsGrid.qml tests/test_moewalls_grid.py tests/test_wallpaper_preview_live.py
git commit -m "feat(wallpapers): play and apply MoeWalls clips in the picker"
```

### Task 4: Wire the source into the picker

**Files:**
- Modify: `modules/ii/wallpaperSelector/WallpaperSelectorContent.qml:153-165` (quickDirs), `:534-551` (source combo), `:588-635` (gridLoader/components), `:819-891` (search fields), `:234-290` (keyboard delegation)
- Test: `tests/test_wallpaper_picker.py`

**Interfaces:**
- Consumes: `MoeWalls` singleton (Task 2), `MoeWallsGrid` (Task 3).
- Produces: `root.source === "moewalls"` throughout the picker; arrows/Enter delegated to the active grid.

- [ ] **Step 1: Write the failing wiring test**

Set `SELECTOR = ROOT / "modules/ii/wallpaperSelector/WallpaperSelectorContent.qml"` in the test module.

```python
def test_moewalls_source_and_search_are_wired():
    text = SELECTOR.read_text()
    assert '{ value: "moewalls"' in text
    assert 'source: "moewalls"' in text
    assert "MoeWallsGrid {" in text
    assert "MoeWalls.query = text" in text
    assert "MoeWalls.fetch()" in text


def test_arrows_keep_navigating_grid_while_search_field_is_focused():
    # The MOE search field must not swallow Down/Up the way the local field does.
    text = SELECTOR.read_text()
    moe_field = text.split('id: moeSearchField')[1].split("}\n")[0]
    assert "Qt.Key_Down" not in moe_field
    assert "event.accepted = false" in moe_field
```

- [ ] **Step 2: Run the test and verify it fails**

Run: `python3 -m unittest tests.test_wallpaper_picker -v`
Expected: FAIL on the new assertions.

- [ ] **Step 3: Implement the wiring**

Add a `quickDirs` entry `{ icon: "video_library", name: "MoeWalls   ", source: "moewalls", alwaysVisible: true }` and make the pill's `onClicked` set `root.source = modelData.source` when that field exists (otherwise the existing `setDirectory` path). Add `{ value: "moewalls", displayName: Translation.tr("MoeWalls") }` to `sourceCombo`. Add `moewallsGridComponent` to `gridLoader` and a `MoeWallsGrid` branch with `onWallpaperSelected: path => root.selectWallpaperPath(path)`. Add a separate `ToolbarTextField { id: moeSearchField }` loader active only for `moewalls`, bound to `MoeWalls.query` with a 500 ms debounce and `onAccepted: MoeWalls.fetch()`; unlike the local field it must not accept Up/Down so `Keys.onPressed` on the root keeps navigating the grid. Keep the existing `onlineSearchField` loader inactive for `moewalls`.

- [ ] **Step 4: Run the tests and syntax check and verify they pass**

Run: `python3 -m unittest tests.test_wallpaper_picker -v && tests/qml-compile-check.sh`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/wallpaperSelector/WallpaperSelectorContent.qml tests/test_wallpaper_picker.py
git commit -m "feat(wallpapers): expose MoeWalls in the Live walls tab"
```

### Task 5: Translations and final verification

**Files:**
- Modify: `translations/en_US.json` (add "MoeWalls", "Search MoeWalls"), `tests/shell-tests/tst_translation.qml:70-76` (bump pin from 2020 to 2022)

**Interfaces:**
- Consumes: labels introduced in Task 4.
- Produces: translated picker labels and a passing English key-count pin.

- [ ] **Step 1: Write the failing pin test change**

Change `waitForTranslations(2020)` and the `>= 2020` comparison in `tst_translation.qml` to `2022`; add the two keys to `en_US.json` with their English values.

- [ ] **Step 2: Run the translation test and verify it fails before the data change**

Run: `QUICKSHELL_TEST_FILES=tst_translation.qml timeout 45 qs -p tests/shell-tests`
Expected: FAIL (`English translations are missing keys added by this checkout`) before the keys are added.

- [ ] **Step 3: Add the keys**

Add `"MoeWalls": "MoeWalls"` and `"Search MoeWalls": "Search MoeWalls"` to `en_US.json`; leave other locales to fall back to English.

- [ ] **Step 4: Run all targeted verification**

Run:
```bash
python3 -m unittest tests.test_moewalls_search tests.test_moewalls_grid tests.test_wallpaper_picker tests.test_wallpaper_preview_live -v
tests/qml-compile-check.sh
QUICKSHELL_TEST_FILES=tst_moewalls.qml timeout 45 qs -p tests/shell-tests
QUICKSHELL_TEST_FILES=tst_translation.qml timeout 45 qs -p tests/shell-tests
```
Expected: all PASS; hosted runs print `failed=0`.

- [ ] **Step 5: Commit and report evidence**

```bash
git add translations/en_US.json tests/shell-tests/tst_translation.qml
git commit -m "chore(i18n): add MoeWalls picker labels"
```
Report each command, its exit status and the `failed=0` lines in the final summary.
