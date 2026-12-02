# Per-app pin rule implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Add a dedicated "Pin (Always on top)" parameter to the App window rules list, independent of opacity and mode, with legacy PiP pinning preserved.

**Architecture:** One `pin` boolean on each rule. `WindowMode.rulePins()` is the single decision helper (including the legacy `disableOpacity` fallback) used by the rules-file writer, `wantsAlwaysOnTop()` and the settings widget. The existing reconcile loop pins/unpins open windows.

**Tech Stack:** Quickshell/QML 6, hosted Qt Quick tests (`QUICKSHELL_TEST_FILES`), Python 3 unittest.

**Spec:** `docs/superpowers/specs/2026-12-02-app-rule-pin-design.md`

## Global Constraints

- Work in place on `main`; do not touch the user's modified files (`install.sh`, `sync.sh`, `scripts/tui/end4pc-fast-sync`, `tests/qml-compile-check.sh`).
- No new service, no second rule list, no keybind changes.
- Backward compatible: `pin === undefined && disableOpacity === true` still pins; explicit `false` wins.
- Targeted hosted tests: `QUICKSHELL_TEST_FILES=tst_window_mode.qml,tst_app_window_rules.qml timeout 45 qs -p tests/shell-tests`.
- Full suite has a pre-existing flaky failure (`tst_unified_settings.qml`, 1 failure at baseline); report it, do not attribute it to this change.

## Review Focus

- A rule with `pin: true` and `disableOpacity: false` emits `pin = true` but not `opaque = true` — Task 1 test.
- A rule with `disableOpacity: true` and no `pin` still pins (upgrade safety), but explicit `pin: false` stops it — Task 1 tests.
- A mode-redundant rule is still written when it pins — Task 1 test.
- A title-scoped pin rule emits the `initial_title` pin rule — Task 1 test.
- The settings widget round-trips `pin` and shows the switch — Task 2 tests.

---

## Task 1: Pin decision and generated rules

**Files:**
- Modify: `services/WindowMode.qml`
- Modify: `modules/common/Persistent.qml` (comment only)
- Test: `tests/shell-tests/tst_window_mode.qml`

**Interfaces:**
- Produces: `WindowMode.rulePins(rule) -> bool`, `WindowMode.hasPinRules: bool`; rule field `pin`.
- Consumes: `Config.options.hyprland.windowMode.appRules`.

- [ ] **Step 1: Write failing tests for pin-only, opacity-only, legacy, redundant mode, initial title, span**

Add to `tests/shell-tests/tst_window_mode.qml`:
```
test_a_pin_only_rule_emits_pin_but_not_opaque
test_an_opacity_only_rule_does_not_pin
test_a_legacy_opacity_rule_still_pins_when_pin_is_undefined
test_an_explicit_false_pin_overrides_the_legacy_opacity_pin
test_wantsAlwaysOnTop_uses_the_pin_field
test_a_pin_rule_is_written_even_when_its_mode_is_redundant
test_a_title_scoped_pin_rule_emits_the_initial_title_pin_rule
test_a_span_rule_with_pin_emits_pin
```

- [ ] **Step 2: Run targeted tests; verify they fail for the missing `pin` behavior**

Run: `QUICKSHELL_TEST_FILES=tst_window_mode.qml timeout 45 qs -p tests/shell-tests`
Expected: the new tests fail; the 49 existing tests pass.

- [ ] **Step 3: Implement `rulePins`, `hasPinRules` and the rules-file changes**

`rulePins(rule)` returns `rule?.pin === true || (rule?.pin === undefined && rule?.disableOpacity === true)`.
`wantsAlwaysOnTop()` delegates to it. `rulesSource()` uses a local `pin`, keeps a redundant rule when `pin` is set, emits `opaque`/`pin` independently, emits the initial-title rule for `pin` or opacity, and adds `pin = true` to span rules. `onWindowOpened()` schedules reconcile for pin rules on its early-return paths. Add `hasPinRules` to `status()` and update the `Persistent.qml` comment.

- [ ] **Step 4: Run targeted tests; verify green**

Run: `QUICKSHELL_TEST_FILES=tst_window_mode.qml timeout 45 qs -p tests/shell-tests`
Expected: all tests pass, no QML errors.

- [ ] **Step 5: Commit**

```bash
git add services/WindowMode.qml modules/common/Persistent.qml tests/shell-tests/tst_window_mode.qml docs/superpowers/specs/2026-12-02-app-rule-pin-design.md docs/superpowers/plans/2026-12-02-app-rule-pin.md
git commit -m "feat(window-mode): dedicated pin rule independent of opacity"
```

---

## Task 2: Settings switch

**Files:**
- Modify: `modules/common/widgets/AppWindowRules.qml`
- Test: `tests/shell-tests/tst_app_window_rules.qml`

**Interfaces:**
- Consumes: `WindowMode.appRules` (with optional `pin`), `WindowMode.rulePins()`.
- Produces: `pin` on snapshot entries, `entryPin` role, "Pin (Always on top)" ConfigSwitch, header pin icon.

- [ ] **Step 1: Write failing tests for the pin field round trip**

Add to `tests/shell-tests/tst_app_window_rules.qml`:
```
test_a_new_rule_defaults_to_unpinned
test_the_pin_field_survives_a_snapshot_round_trip
```

- [ ] **Step 2: Run targeted tests; verify they fail**

Run: `QUICKSHELL_TEST_FILES=tst_app_window_rules.qml timeout 45 qs -p tests/shell-tests`
Expected: new tests fail, the 7 existing tests pass.

- [ ] **Step 3: Add the field and the switch**

Carry `pin` through `snapshot()`, `configSnapshot()` (using `WindowMode.rulePins(rule)`), `loadFromConfig()` and `addEntry()`. Add `entryPin`, a ConfigSwitch ("Pin (Always on top)", icon `keep`, description noting independence from opacity) and a small `keep` icon in the collapsed header visible when pinned.

- [ ] **Step 4: Run targeted tests; verify green**

Run: `QUICKSHELL_TEST_FILES=tst_app_window_rules.qml timeout 45 qs -p tests/shell-tests`
Expected: all tests pass, no QML errors.

- [ ] **Step 5: Commit**

```bash
git add modules/common/widgets/AppWindowRules.qml tests/shell-tests/tst_app_window_rules.qml
git commit -m "feat(settings): add Always on top switch to app window rules"
```

---

## Task 3: Config documentation and translations

**Files:**
- Modify: `modules/common/Config.qml` (comment only)
- Modify: `translations/en_US.json`

- [ ] **Step 1: Add the new strings to `translations/en_US.json`**

Keys: `Pin (Always on top)`, `Keep this window above other windows, like Super + P. Independent of the mode and of Disable opacity.`

- [ ] **Step 2: Document the rule shape in `Config.qml`**

Update the `windowMode.appRules` comment to list `class`, `title`, `mode`, `disableOpacity`, `pin`.

- [ ] **Step 3: Verify translations parse and config tests pass**

Run: `python3 -c "import json; json.load(open('translations/en_US.json')); print('ok')"` and `tests/run-python-tests.sh`
Expected: `ok`; Python tests green (or only pre-existing failures).

- [ ] **Step 4: Commit**

```bash
git add modules/common/Config.qml translations/en_US.json
git commit -m "docs(settings): document pin rule and add English labels"
```

---

## Task 4: Full verification and review

- [ ] **Step 1: Run compile check and both hosted suites together**

Run: `tests/qml-compile-check.sh` then `QUICKSHELL_TEST_FILES=tst_window_mode.qml,tst_app_window_rules.qml timeout 60 qs -p tests/shell-tests`
Expected: compile check clean; both suites pass.

- [ ] **Step 2: Run the full hosted suite**

Run: `SHELL_TEST_TIMEOUT_SECONDS=110 tests/run-shell-tests.sh`
Expected: no new failures beyond the pre-existing flaky `tst_unified_settings.qml`.

- [ ] **Step 3: Whole-branch review against the spec; fix Critical/Important findings with RED→GREEN tests**
