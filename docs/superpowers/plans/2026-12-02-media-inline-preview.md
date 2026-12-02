# Media Inline Preview Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show a thumbnail of the highlighted image or video inside its Media-tab result row after about one second.

**Architecture:** Media results carry a stable `mediaKind` and the file path. `SearchItem.qml` starts a 1000 ms timer when its row becomes current and only for image/video kinds, then activates an inline `ThumbnailImage` that reuses the existing freedesktop thumbnail cache and ffmpeg fallback.

**Tech Stack:** Quickshell/QML 6, `ThumbnailImage.qml`, Python 3 unittest, hosted shell tests.

**Spec:** `docs/superpowers/specs/2026-12-02-media-inline-preview-design.md`

## Global Constraints

- Reuse `ThumbnailImage.qml`; do not add a new media decoder or persistent index.
- Waffle start menu unchanged; no new translatable strings.
- Keep result execution, ordering, tabs and the 15-result cap unchanged.
- `pytest` is not installed in this environment: run Python tests with `python3 -m unittest <module>`.
- Work in place on `main` (user's choice); stage only files named in each task.

## Review Focus

- Highlighting an image result and leaving it alone for ~1 s shows its thumbnail — pinned in Task 2 (`test_preview_timer_and_loader`) and visual check.
- Highlighting a video result shows a poster frame via the existing video thumbnail path — pinned in Task 2 (`test_video_kind_supported`).
- Highlighting an audio result never starts the preview — pinned in Task 2 (`test_audio_kind_excluded`).
- Moving the highlight away before 1 s cancels the preview — pinned in Task 2 (`test_timer_stops_when_not_selected`).
- `SearchItem` delegate errors (`itemName`, `parent.height`) do not reappear when media rows render — pinned in Task 2 (`test_delegate_errors_fixed`) and visual check.

---

### Task 1: Carry media kind and path on results

**Files:**
- Modify: `modules/common/models/LauncherSearchResult.qml:9-25`
- Modify: `services/LauncherSearch.qml` (media factories block)
- Test: `tests/test_media_result_fields_wiring.py` (new)

**Interfaces:**
- Consumes: `mediaSearchResults` entries from `media-search` (`path`, `kind`).
- Produces: `LauncherSearchResult.mediaKind: string = ""`; media factories set `rawValue: item.path` and `mediaKind: item.kind`.

- [ ] **Step 1: Write the failing static wiring test**

`tests/test_media_result_fields_wiring.py` (unittest, `source(path)` from `REPO = Path(__file__).resolve().parents[1]`):
- `test_result_has_media_kind`: `LauncherSearchResult.qml` contains `property string mediaKind: ""`.
- `test_media_factory_sets_fields`: `LauncherSearch.qml` media-factory block contains `rawValue: item.path` and `mediaKind: item.kind`.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_media_result_fields_wiring -v`
Expected: FAIL on both assertions.

- [ ] **Step 3: Add the fields**

Add `property string mediaKind: ""` to `LauncherSearchResult.qml`. In the `mediaFactories` map in `LauncherSearch.qml`, add `rawValue: item.path` and `mediaKind: item.kind` beside `name`/`comment`. Do not change other factories.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m unittest tests.test_media_result_fields_wiring -v`
Expected: PASS (2 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/common/models/LauncherSearchResult.qml services/LauncherSearch.qml tests/test_media_result_fields_wiring.py
git commit -m "feat(media): carry file path and kind on search results"
```

---

### Task 2: Inline preview in the highlighted row

**Files:**
- Modify: `modules/ii/overview/SearchItem.qml:203-226`
- Test: `tests/test_media_preview_wiring.py` (new)

**Interfaces:**
- Consumes: `LauncherSearchResult.rawValue`, `.mediaKind` (Task 1), `ThumbnailImage.qml` (`sourcePath`, `generateThumbnail`, `sourceSize`).
- Produces: `Timer { id: mediaPreviewTimer; interval: 1000 }`, `Loader { id: mediaPreviewLoader }`, `readonly property bool mediaPreviewActive` on `SearchItem`.

- [ ] **Step 1: Write the failing static wiring test**

`tests/test_media_preview_wiring.py`:
- `test_preview_timer_and_loader`: `SearchItem.qml` contains `id: mediaPreviewTimer`, `interval: 1000`, `id: mediaPreviewLoader`, `sourcePath: root.rawValue` and `ThumbnailImage`.
- `test_video_kind_supported`: the preview activation condition contains `root.mediaKind === "video"`.
- `test_audio_kind_excluded`: the activation condition does not contain `"audio"`.
- `test_timer_stops_when_not_selected`: the timer's stop/reset is guarded by `root.selected`.
- `test_delegate_errors_fixed`: no bare `itemName ==` remains (use `root.itemName ==`), and no `size: parent.height` remains.

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 -m unittest tests.test_media_preview_wiring -v`
Expected: FAIL on all five assertions.

- [ ] **Step 3: Implement the preview and fix the delegate errors**

In `SearchItem.qml`:
- add `readonly property bool mediaPreviewActive: mediaPreviewLoader.active`;
- add `Timer { id: mediaPreviewTimer; interval: 1000; repeat: false; onTriggered: mediaPreviewLoader.active = true }`;
- restart the timer when `root.selected && (root.mediaKind === "image" || root.mediaKind === "video")`; stop it and set `mediaPreviewLoader.active = false` otherwise (use `onSelectedChanged` plus `onMediaKindChanged`);
- add a right-side `Loader { id: mediaPreviewLoader; active: false; sourceComponent: ThumbnailImage { sourcePath: root.rawValue; generateThumbnail: true; sourceSize: Qt.size(96, 64); fillMode: Image.PreserveAspectCrop } }` inside the row, with a fixed preferred width/height from existing `Appearance` tokens;
- change lines 205-206 to `root.itemName ==`, and replace `size: parent.height` at line 225 with a stable size derived from `root.height`.
- Keep the "Open" action text visible.

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 -m unittest tests.test_media_preview_wiring -v`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add modules/ii/overview/SearchItem.qml tests/test_media_preview_wiring.py
git commit -m "feat(media): preview highlighted image and video results"
```

---

### Task 3: Verification and live visual check

**Files:** none (verification only).

- [ ] **Step 1: Python suites**

Run: `python3 -m unittest discover -s tests -p 'test_*.py'`
Expected: all PASS.

- [ ] **Step 2: Hosted shell suite**

Run: `bash tests/run-shell-tests.sh`
Expected: only the known pre-existing `tst_unified_settings.qml` failure may remain.

- [ ] **Step 3: Deploy and reload the live config**

Copy the changed files into `~/.config/quickshell/end4-pC` (do not run full `sync.sh --delete`), restart `qs -c end4-pC`, open the launcher via `qs -c end4-pC ipc call search open`, select the Media tab, type `png`, highlight a result and take a screenshot after 1 s.

- [ ] **Step 4: Commit verification-driven fixes, if any**

Use explicit paths, never `git add -A` (the working tree has unrelated user work).
