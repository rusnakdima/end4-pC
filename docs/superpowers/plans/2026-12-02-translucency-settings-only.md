# Translucency Scoped to Settings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make non-Settings surfaces opaque again while leaving Settings' translucency untouched.

**Architecture:** Restore the pre-migration opaque tokens at non-Settings call sites, revert the shared `colUiPopupBackground` alias, and make the two shared components (`Toolbar`, `GroupedList`) explicit at the few callers that need the opposite treatment. Static tests are inverted outside Settings; Settings tests and the semantic tokens stay.

**Tech Stack:** QuickShell/QML, Python `unittest`, hosted Qt Quick tests.

**Spec:** `docs/superpowers/specs/2026-12-02-translucency-settings-only-design.md`

## Global Constraints

- Repo `/mnt/Other/THEMES/end4-pC`, branch `main`; push to `origin/main` at the end.
- Do not run `sync.sh`; no live shell reload without the human partner's request.
- Hosted tests need `XDG_CURRENT_DESKTOP=Hyprland`, `XDG_SESSION_DESKTOP=hyprland`, and `tests/run-shell-tests.sh` with `SHELL_TEST_TIMEOUT_SECONDS`.
- Known pre-existing failures (verified on clean HEAD in the previous task): full `qml-compile-check.sh`, `test_preview_size.sh` compile step, `tst_unified_settings.qml` content-y assertion, 45 functional-coverage unmapped areas.
- Do not touch other workers' uncommitted files.

## Review Focus

- Settings must remain pixel-identical: `DashboardContent.qml` Toolbar keeps `colSurfacePane`, `GroupedList` default stays `colSurfaceCard`. → Task 3 static assertions.
- Legacy popup callers must be solid while Settings search popup stays translucent. → Task 1 static assertion on the alias and `SettingsSearchPane.qml`.
- No Settings page regressed to an opaque `*Base` fill. → Task 4 scoped guard.
- Pre-existing failures must not be mistaken for regressions. → Task 4 baseline comparison.
- Other workers' uncommitted files must stay out of commits. → Task 4 `git status` / explicit `git add`.

---

### Task 1: Revert the shared popup alias

**Files:** `modules/common/Appearance.qml:137`
**Test:** `tests/test_settings_audit_fixes.py`

- [ ] **Step 1: Write the failing test** asserting `colUiPopupBackground` resolves to `colLayer1Base` (and keeps the OLED `"#000000"` case), and that `SettingsSearchPane.qml` still uses `colSurfacePopup`.
- [ ] **Step 2:** run `python3 -m unittest tests.test_settings_audit_fixes -v`; expect FAIL.
- [ ] **Step 3:** restore the original derivation of `colUiPopupBackground` from commit `830194b`.
- [ ] **Step 4:** rerun the test; expect PASS.
- [ ] **Step 5:** commit `fix(ui): restore opaque popup background token`.

### Task 2: Restore directly migrated non-Settings surfaces

**Files:** 19 files listed in `docs/superpowers/specs/2026-12-02-translucency-settings-only-design.md` §Approach 2, plus `tests/test_settings_audit_fixes.py`
**Test:** inverted `test_popup_surfaces_use_semantic_tokens` and `test_overlay_surfaces_use_semantic_tokens`

- [ ] **Step 1:** invert both static tests to assert the original opaque assignments from commit `830194b`.
- [ ] **Step 2:** run them; expect FAIL.
- [ ] **Step 3:** restore each original token exactly.
- [ ] **Step 4:** run both tests plus targeted `qml-compile-check.sh`; expect PASS (compile diagnostics compared to baseline).
- [ ] **Step 5:** commit `fix(ui): make non-settings surfaces opaque again`.

### Task 3: Scope the shared components

**Files:** `modules/common/widgets/Toolbar.qml:19`, `modules/ii/settings/DashboardContent.qml:347`, `modules/ii/sidebarRight/nightLight/NightLightDialog.qml` (4 callers), `modules/ii/bar/NetworkSpeedPopup.qml:184`, `tests/test_settings_audit_fixes.py`

- [ ] **Step 1:** write failing tests: Toolbar default is `m3colors.m3surfaceContainer`; `DashboardContent.qml` sets `colBackground: colSurfacePane`; the 5 non-Settings callers set `bgcolor: colLayer1Base`; `GroupedList.qml` default stays `colSurfaceCard`.
- [ ] **Step 2:** run them; expect FAIL.
- [ ] **Step 3:** apply the explicit overrides and restore the Toolbar default.
- [ ] **Step 4:** run tests; expect PASS.
- [ ] **Step 5:** commit `fix(ui): scope shared surfaces per caller`.

### Task 4: Verification, documentation and push

**Files:** `tests/test_settings_audit_fixes.py` (scope guard), plan/spec docs

- [ ] **Step 1:** rewrite `test_no_opaque_surface_fills` to ban `*Base` only in Settings-owned surfaces, and add a test that non-Settings surfaces are opaque.
- [ ] **Step 2:** run it; expect PASS after Task 3 (write a failing canary first if needed).
- [ ] **Step 3:** run full Python suite, hosted `tst_unified_settings.qml` + `tst_surface_tokens.qml`, targeted QML compile, functional-coverage and `git status`.
- [ ] **Step 4:** ask the human partner to confirm the visual result; do not reload their shell unasked.
- [ ] **Step 5:** commit docs and push `main` to `origin/main`.
