# Session Restore Workspace and Monitor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the next login put every saved app back on the workspace and monitor it occupied at the last Logout/Shutdown/Reboot, relaunch all of them silently, without fixing any app to a permanent workspace.

**Architecture:** Keep hypr-persist 0.1.2 as the save/restore engine and its `last.toml` as the single source of truth. At the fresh pre-exit save, derive Hyprland workspace→monitor rules from that snapshot into a generated Lua file, loaded by a managed block in `hyprland.lua`, so the binding exists before apps launch. After upstream restore, reconcile: re-bind workspaces whose windows now exist and silently relaunch any saved window that did not come up.

**Tech Stack:** Bash (`sessionctl.sh`), Python 3 with `tomllib`/`json` (`layout.py`, patch script), Hyprland Lua workspace rules and dispatchers, unittest.

**Spec:** `docs/superpowers/specs/2026-12-05-session-restore-workspace-monitor-design.md`

## Global Constraints

- No app→workspace window rules; no fixed per-app placement. Manual placement stays free.
- No fork of hypr-persist; do not change its TOML schema or `services/SessionRestore.qml`.
- Only monitors currently reported by `hyprctl -j monitors` may be written into rules or dispatches.
- `scripts/hypr-session-restore/sessionctl.sh` stays the only shell↔daemon bridge; every command still prints one JSON object on stdout.
- `--no-session-restore` / `SESSION_RESTORE=0` must still skip all of this.
- Offline tests must run with fake `hypr-persist` and fake `hyprctl`; no Hyprland required.

## Review Focus

- **Saved monitor disconnected at next login** → no rule and no dispatch for it, no invented name; test in Task 1 (`connected` filter) and Task 3 (`prepare-exit` with reduced monitor list).
- **Two windows with the same class on different workspaces** (e.g. two Zen windows) → multiset matching must not treat the second as already live; test in Task 1.
- **`launch_cmd` empty or blank** → skip relaunch, never dispatch an empty command; test in Task 1.
- **`hyprctl` unavailable** → reconciliation is skipped and `restore` still reports `ok`; test in Task 3.
- **Dispatch failure during reconciliation** → `misc:focus_on_activate` is restored to its prior value; test in Task 3.
- **User edits in the generated file outside the managed block** → preserved across idempotent rewrites; test in Task 1.

---

### Task 1: Layout module (pure logic + CLI)

**Files:**
- Create: `scripts/hypr-session-restore/layout.py`
- Test: `tests/test_session_restore_layout.py`

**Interfaces:**
- Consumes: hypr-persist `last.toml` (`[[window]]` entries with `app_id`, `launch_cmd`, `workspace`, `monitor`), `hyprctl -j monitors` JSON.
- Produces:
  - `read_windows(path: Path) -> list[dict[str, str]]`
  - `build_rules(windows: list[dict[str, str]], connected: list[str]) -> str`
  - `render_file(existing: str, block: str) -> str`
  - `missing_windows(windows: list[dict[str, str]], clients_json: str, live: list[str]) -> list[dict[str, str]]`
  - CLI: `rules --session PATH --monitors-json JSON`, `write --session PATH --monitors-json JSON --file PATH`, `missing --session PATH --clients-json JSON --live CLASS:WS ...`

- [ ] **Step 1: Write failing tests** in `tests/test_session_restore_layout.py`
  - `test_read_windows_parses_all_fields`: a TOML with two `[[window]]` entries, one `launch_cmd` containing spaces and env assignments; assert exact dict values.
  - `test_build_rules_binds_only_connected_monitors`: windows on `eDP-1` and `DP-2`, `connected=["eDP-1"]`; assert the block contains `hl.workspace_rule({ workspace = "3", monitor = "eDP-1" })` and not `"DP-2"`.
  - `test_build_rules_deduplicates_workspace_monitor_pairs`: two windows on the same workspace/monitor; assert exactly one rule line.
  - `test_render_file_preserves_user_text_and_is_idempotent`: existing file with a hand-written line plus an old managed block; assert the hand-written line survives and `render_file(render_file(x, b), b) == render_file(x, b)`.
  - `test_missing_windows_handles_duplicate_classes`: two `zen` windows (`11`, `19`), live `zen:11`; assert only the `19` entry is returned.
  - `test_missing_windows_skips_blank_launch_cmd`: one window with `launch_cmd = ""`; assert it is not returned.

- [ ] **Step 2: Run the tests and see them fail**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_session_restore_layout -v
```
Expected: FAIL (`ModuleNotFoundError` for `layout` or missing file).

- [ ] **Step 3: Implement `scripts/hypr-session-restore/layout.py`**
  Use `tomllib` for the session file and `json` for the hyprctl output. Marker strings `-- >>> end4-pC session workspaces` / `-- <<< end4-pC session workspaces`. `build_rules` emits one `hl.workspace_rule({ workspace = "<ws>", monitor = "<mon>" })` line per unique pair, ordered by numeric workspace; skip blank/missing monitors and monitors not in `connected`. `missing_windows` parses `hyprctl -j clients` objects (`class`, `workspace.name`) into a multiset and subtracts the supplied `live` entries; skip entries with a blank `launch_cmd`. Keep the CLI output machine-readable (rules to stdout, `missing` as JSON).

- [ ] **Step 4: Run the tests and make sure they pass**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_session_restore_layout -v
```
Expected: all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/hypr-session-restore/layout.py tests/test_session_restore_layout.py
git commit -m "feat(session-restore): add layout rules and reconciliation helpers"
```

### Task 2: Load the generated rules at Hyprland start

**Files:**
- Create: `scripts/hyprland/patch-session-workspaces.py`
- Modify: `scripts/hypr-session-restore/deploy.sh`
- Test: `tests/test_session_restore_wiring.py`

**Interfaces:**
- Consumes: `layout.py` markers from Task 1 (same start/end marker strings).
- Produces: `patch(text: str) -> tuple[str, int]` in `patch-session-workspaces.py`; managed block in `~/.config/hypr/hyprland.lua` that requires `hyprland/shellOverrides/sessionWorkspaces` when the file exists.

- [ ] **Step 1: Write failing tests** in `tests/test_session_restore_wiring.py`
  - Import `patch` from `scripts/hyprland/patch-session-workspaces.py` and assert: (a) a plain `hyprland.lua` gains the managed block, (b) `patch(patch(text)[0])[1] == 0`, (c) an existing user `require` line is preserved.
  - Assert `scripts/hypr-session-restore/deploy.sh` references `patch-session-workspaces.py`.

- [ ] **Step 2: Run the tests and see them fail**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_session_restore_wiring -v
```
Expected: FAIL on the new assertions.

- [ ] **Step 3: Implement the patch script and wire deploy**
  Mirror `patch-session-restore.py`: `START`/`END` markers, a require guarded by `is_file_exists(HOME .. "/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua")`, and `require("hyprland/shellOverrides/sessionWorkspaces")`. In `deploy.sh`, call the patch when `hyprland.lua` exists, honour `--dry-run`, and keep the existing execs/config seeding untouched.

- [ ] **Step 4: Run the tests and make sure they pass**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_session_restore_wiring -v
```
Expected: all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/hyprland/patch-session-workspaces.py scripts/hypr-session-restore/deploy.sh tests/test_session_restore_wiring.py
git commit -m "feat(session-restore): load generated workspace bindings at startup"
```

### Task 3: Wire save and restore in sessionctl.sh

**Files:**
- Modify: `scripts/hypr-session-restore/sessionctl.sh`
- Test: `tests/test_session_restore_helper.py`

**Interfaces:**
- Consumes: `layout.py` CLI from Task 1 (`write`, `missing`), env overrides `HYPERSIST_BIN`, `HYPERSIST_SESSION_DIR`, `HYPERSIST_CONFIG`; new overrides `HYPRCTL_BIN` (default `hyprctl`) and `HYPRLAND_WORKSPACES_FILE` (default `$HOME/.config/hypr/hyprland/shellOverrides/sessionWorkspaces.lua`).
- Produces: `prepare-exit on|off` additionally writes the generated Lua file; `restore [name]` additionally re-binds saved workspaces and relaunches missing windows, emitting the same JSON shape as before.

- [ ] **Step 1: Write failing tests** in `tests/test_session_restore_helper.py`
  - `test_prepare_exit_writes_workspace_rules_from_a_fresh_snapshot`: fake hypr-persist writes a known `last.toml` when called with `save`, fake hyprctl returns `monitors` JSON; after `prepare-exit on`, the generated file contains the saved `eDP-1` rule and no `DP-2` rule.
  - `test_prepare_exit_off_leaves_workspace_rules_untouched`: pre-create the generated file with custom text; run `prepare-exit off`; assert unchanged.
  - `test_restore_rebinds_and_relaunches_missing_windows_silently`: fake hyprctl logs calls; fake clients JSON contains only one of two saved windows; assert the log contains `dispatch moveworkspacetomonitor`, `keyword misc:focus_on_activate false`, `dispatch exec [workspace <ws> silent] <launch_cmd>`, and a final `keyword misc:focus_on_activate true`.
  - `test_restore_without_hyprctl_still_succeeds`: `HYPRCTL_BIN` points to a missing binary; assert `ok: true` and no crash.
  - `test_restore_restores_focus_setting_after_a_failed_dispatch`: fake hyprctl fails on one dispatch; assert the final focus keyword is still `true`.

- [ ] **Step 2: Run the tests and see them fail**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_session_restore_helper -v
```
Expected: FAIL on the new assertions.

- [ ] **Step 3: Implement the helper changes**
  In `prepare-exit`, after a successful `hypr-persist save`, query `hyprctl -j monitors`; if available, call `layout.py write --session "$SESSION_DIR/last.toml" --monitors-json <json> --file "$HYPRLAND_WORKSPACES_FILE"`, ignoring a missing `hyprctl` but surfacing a genuinely failed write in the JSON `error`. In `restore`, after the binary succeeds, query `hyprctl -j monitors` and `hyprctl -j clients`, call `layout.py missing`, temporarily set `misc:focus_on_activate false` (remember and restore the prior value from `hyprctl -j getoption misc:focus_on_activate`), dispatch `moveworkspacetomonitor <ws> <mon>` per saved pair with live windows, then `dispatch exec "[workspace <ws> silent] <launch_cmd>"` per missing window. Never dispatch an empty command; skip absent monitors. Keep stdout to exactly one JSON object.

- [ ] **Step 4: Run the tests and make sure they pass**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_session_restore_helper -v
```
Expected: all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add scripts/hypr-session-restore/sessionctl.sh tests/test_session_restore_helper.py
git commit -m "feat(session-restore): restore saved monitor layout and missing apps"
```

### Task 4: Documentation and live verification

**Files:**
- Modify: `docs/session-restore.md`
- Modify: `docs/superpowers/specs/2026-12-05-session-restore-workspace-monitor-design.md` (record the `persistent` decision and timeouts chosen in Task 3)
- Test: full suite plus a live check

**Interfaces:**
- Consumes: Tasks 1–3.

- [ ] **Step 1: Document the behaviour** in `docs/session-restore.md`: workspace→monitor rules are generated from the fresh snapshot, apps remain freely placeable, missing apps are silently relaunched, and a disconnected monitor falls back to default placement.

- [ ] **Step 2: Run all offline gates**

```bash
cd /mnt/Other/THEMES/end4-pC
bash tests/run-python-tests.sh
bash tests/test-gen-qs-modules.sh
bash tests/test_qml_compile_check.sh
bash tests/test-session-restore-install.sh
bash tests/integration-session-restore.sh
```
Expected: `AUDIT` tests OK, QML compile check PASS, install test PASS, integration test PASS or exit 77 (skipped).

- [ ] **Step 3: Live check on the real desktop**
  Run `qs -c end4-pC ipc call sessionRestore save`, inspect the generated Lua file, then reboot with the Session menu. After login, confirm each window from `last.toml` is on its saved `workspace` **and** `monitor`, and that no workspace was focused during restore. Move one app to a different workspace/monitor manually, save again, reboot, and confirm the new placement is remembered.

- [ ] **Step 4: Commit**

```bash
git add docs/session-restore.md docs/superpowers/specs/2026-12-05-session-restore-workspace-monitor-design.md
git commit -m "docs(session-restore): document workspace and monitor restoration"
```
