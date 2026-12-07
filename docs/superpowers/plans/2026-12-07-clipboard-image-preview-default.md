# Right-side clipboard image preview by default Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the right-side clipboard image preview as the default for fresh installs and devices without an explicit override, and make it effective on `dmitriy@archpc`.

**Architecture:** One typed default in `Config.qml` flows into the generated `defaults/system-config.json`; the layered config then applies it unless a user file overrides it. No QML UI changes: `SearchWidget.qml` already opens the popover when the setting is true, and `SearchItem.qml` keeps the inline thumbnail as the opt-out path.

**Tech Stack:** QML typed defaults, Python snapshot generator, Python unittest, `sync.sh` deploy over SSH.

**Spec:** `docs/superpowers/specs/2026-12-07-clipboard-image-preview-default-design.md`

## Global Constraints

- Existing user files with an explicit `false` keep their choice; user overrides win over system defaults.
- Do not remove the inline-thumbnail path in `SearchItem.qml`.
- `defaults/system-config.json` must stay byte-identical to `scripts/generate-system-config.py` output.
- Never force a shell reload while the session is locked (`locked-secure` on archpc at planning time).

## Review Focus

- A user who explicitly turned the preview off must keep the inline thumbnails — pinned by the layered-config precedence, not by a test here; no repo change touches user files.
- Regeneration must stay byte-stable — `test_regeneration_is_byte_stable`.
- archpc's user file has no key for the setting, so the new default applies there once deployed — verified after sync.
- The setting must be exposed in Settings — already present in `SpotlightConfig.qml`; not changed here.
- Watchers must remain active — already active on both hosts; not changed here.

---

### Task 1: Default the preview on in the repo

**Files:**
- Modify: `modules/common/Config.qml` (`property bool clipboardPreviewPopup` in the `search` JsonObject)
- Modify: `defaults/system-config.json` (regenerated)
- Test: `tests/test_system_config_snapshot.py`

**Interfaces:**
- Consumes: `scripts/generate-system-config.py` snapshot generator contract.
- Produces: `search.clipboardPreviewPopup == true` in the system layer.

- [ ] **Step 1: Write the failing test**

Add to `SystemConfigSnapshotTests` in `tests/test_system_config_snapshot.py`:

```python
def test_clipboard_preview_is_on_by_default(self):
    data = json.loads(SNAPSHOT.read_text(encoding="utf-8"))
    self.assertIs(data["search"]["clipboardPreviewPopup"], True)
    self.assertIn(
        "property bool clipboardPreviewPopup: true",
        (REPO / "modules/common/Config.qml").read_text(encoding="utf-8"),
    )
```

- [ ] **Step 2: Run it to verify it fails**

Run: `python3 -m unittest tests.test_system_config_snapshot -v`
Expected: FAIL on `test_clipboard_preview_is_on_by_default`.

- [ ] **Step 3: Change the typed default and regenerate the snapshot**

In `modules/common/Config.qml`, change `property bool clipboardPreviewPopup: false` to `property bool clipboardPreviewPopup: true`. Then run:

```bash
python3 scripts/generate-system-config.py --out defaults/system-config.json
```

- [ ] **Step 4: Run the tests**

Run: `python3 -m unittest tests.test_system_config_snapshot tests.test_config_precedence -v`
Expected: PASS, including byte-stable regeneration.

- [ ] **Step 5: Commit**

```bash
git add modules/common/Config.qml defaults/system-config.json tests/test_system_config_snapshot.py docs/superpowers/specs/2026-12-07-clipboard-image-preview-default-design.md docs/superpowers/plans/2026-12-07-clipboard-image-preview-default.md
git commit -m "fix(clipboard): show image preview on the right by default"
```

### Task 2: Deploy to archpc and verify

**Files (remote, no repo changes):**
- `~/.config/quickshell/end4-pC/defaults/system-config.json`
- `~/.config/quickshell/end4-pC/modules/common/Config.qml`

**Interfaces:**
- Consumes: the two files changed in Task 1, `sync.sh` on archpc.
- Produces: effective `search.clipboardPreviewPopup == true` on archpc after the shell reloads.

- [ ] **Step 1: Preflight archpc**

Check lock status and that archpc's user-overrides.json has no `clipboardPreviewPopup` key. If locked, deploy with `--no-reload` and ask the partner to unlock before the reload step.

- [ ] **Step 2: Copy the two changed files to archpc's checkout**

Copy `modules/common/Config.qml` and `defaults/system-config.json` from this checkout to archpc's `/mnt/Other/THEMES/end4-pC/`.

- [ ] **Step 3: Dry-run and deploy**

Run `bash sync.sh -n` then `bash sync.sh` from archpc's checkout (add `--no-reload` if locked).

- [ ] **Step 4: Verify**

Read the deployed system default and confirm it is `true`, confirm the shell picked up the new config after reload, and confirm this device's own user override remains `true`.

- [ ] **Step 5: Report any manual step**

If archpc was locked, give the exact unlock + reload instruction and stop; do not force a reload.
