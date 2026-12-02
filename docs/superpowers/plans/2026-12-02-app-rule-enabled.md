# App rule Enabled status Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let each app window rule be switched off and back on without deleting it, with the off state saved.

**Architecture:** Add a per-rule `enabled` field. One predicate (`WindowMode.ruleEnabled`) makes disabled rules invisible to matching, generated Hyprland rules, activity flags, and the window-control span check, while the settings widget keeps them in the list. The existing commit/apply/reconcile path restores already-open windows when a rule is switched off.

**Tech Stack:** QuickShell / QML 6, QtTest hosted in a live shell, Python unittest for offline tests.

**Spec:** `docs/superpowers/specs/2026-12-02-app-rule-enabled-design.md`

## Global Constraints

- Only `translations/en_US.json` gains new strings; other locales fall back to English.
- A rule with no `enabled` field is enabled (backward compatibility).
- A disabled rule stays in the list and remains editable; only its effects are suppressed.
- No timer, no master switch, no parked-rules list, no change to Super+P or mode logic.
- Commit each task separately with a conventional commit message.

## Review Focus

- A legacy rule without `enabled` must remain active — pinned by the legacy test in Task 1.
- A disabled span / title-scoped / pin / opacity rule must emit no window rule at all — pinned by the emission test in Task 1.
- A disabled span rule must not block adding a new span rule from the window controls — pinned by the `hasSpanRule` test in Task 1.
- Switching off, editing, and switching on must preserve every other field through the config — pinned by the round-trip test in Task 2.
- A disabled rule must be recognizable in the collapsed list and must not break the hosted widget — pinned by the badge test in Task 2.

---

### Task 1: Make disabled rules inert in the decision logic

**Files:**
- Modify: `services/WindowMode.qml:59-72`, `services/WindowMode.qml:119-157`, `services/WindowMode.qml:297-369`
- Modify: `services/WindowControls.qml:278-283`
- Test: `tests/shell-tests/tst_window_mode.qml`, `tests/shell-tests/tst_window_controls.qml`

**Interfaces:**
- Consumes: `WindowMode.matchRule`, `desiredFloat`, `desiredSpan`, `disablesOpacity`, `wantsAlwaysOnTop`, `rulesSource` (existing pure functions).
- Produces: `WindowMode.ruleEnabled(rule) -> bool` (`rule?.enabled !== false`), used by Task 2's config view.

- [ ] **Step 1: Write failing tests in `tests/shell-tests/tst_window_mode.qml`**

```qml
function test_a_disabled_rule_is_ignored_everywhere() {
    const disabled = [{ "class": "kitty", "mode": "stacking", "disableOpacity": true, "pin": true, "enabled": false }];
    compare(WindowMode.ruleEnabled(disabled[0]), false);
    compare(WindowMode.matchRule("kitty", disabled), null);
    compare(WindowMode.desiredFloat("kitty", "tiling", disabled), null);
    compare(WindowMode.desiredSpan("kitty", disabled), false);
    compare(WindowMode.disablesOpacity("kitty", disabled), false);
    compare(WindowMode.wantsAlwaysOnTop("kitty", disabled), false);
    // The same rule with the switch on still applies.
    const enabled = [{ "class": "kitty", "mode": "stacking", "disableOpacity": true, "pin": true, "enabled": true }];
    compare(WindowMode.ruleEnabled(enabled[0]), true);
    verify(WindowMode.matchRule("kitty", enabled) !== null);
    compare(WindowMode.desiredFloat("kitty", "tiling", enabled), true);
    compare(WindowMode.disablesOpacity("kitty", enabled), true);
    compare(WindowMode.wantsAlwaysOnTop("kitty", enabled), true);
}

function test_a_rule_without_an_enabled_field_is_active() {
    const legacy = [{ "class": "kitty", "mode": "stacking" }];
    compare(WindowMode.ruleEnabled(legacy[0]), true);
    verify(WindowMode.matchRule("kitty", legacy) !== null);
}

function test_a_disabled_rule_emits_no_window_rules() {
    const rules = [
        { "class": "spanapp", "mode": "span", "pin": true, "enabled": false },
        { "class": "zen", "title": "Picture-in-Picture", "mode": "stacking", "disableOpacity": true, "pin": true, "enabled": false },
    ];
    const rect = { "x": 0, "y": 0, "width": 1920, "height": 1080 };
    const source = WindowMode.rulesSource("stacking", rules, rect);
    verify(source.indexOf("spanapp") === -1);
    verify(source.indexOf("zen") === -1);
    verify(source.indexOf("opaque") === -1);
    verify(source.indexOf("pin") === -1);
    verify(source.indexOf("initial_title") === -1);
}
```

- [ ] **Step 2: Write failing test in `tests/shell-tests/tst_window_controls.qml`**

```qml
function test_a_disabled_span_rule_does_not_block_a_new_span_rule() {
    const rules = [{ "class": "remmina", "mode": "span", "enabled": false }];
    verify(!WindowControls.hasSpanRule(rules, "remmina"));
    verify(WindowControls.hasSpanRule([{ "class": "remmina", "mode": "span", "enabled": true }], "remmina"));
}
```

- [ ] **Step 3: Run the hosted tests and confirm the new tests fail**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT` with `failed>0`; failures name the new disabled-rule tests.

- [ ] **Step 4: Implement the predicate and skip disabled rules in `services/WindowMode.qml`**

Add `function ruleEnabled(rule) { return rule?.enabled !== false; }` beside `rulePins()`. Skip disabled rules with `if (!root.ruleEnabled(rule)) continue;` in both `matchRule()` and `rulesSource()`, and add the same filter to `hasSpanRules`, `hasOpacityRules` and `hasPinRules`. Do not change any other decision branch.

- [ ] **Step 5: Filter disabled rules in `services/WindowControls.qml`**

In `hasSpanRule(rules, winClass)`, add `WindowMode.ruleEnabled(rule) &&` to the existing `some()` predicate.

- [ ] **Step 6: Run the hosted tests and confirm they pass**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT passed=<n> failed=0` with the new tests included.

- [ ] **Step 7: Commit**

```bash
cd /mnt/Other/THEMES/end4-pC
git add services/WindowMode.qml services/WindowControls.qml tests/shell-tests/tst_window_mode.qml tests/shell-tests/tst_window_controls.qml
git commit -m "feat(window-mode): let app rules be switched off"
```

### Task 2: Add the Enabled switch and saved status to the settings card

**Files:**
- Modify: `modules/common/widgets/AppWindowRules.qml:103-151`, `modules/common/widgets/AppWindowRules.qml:217-333`, `modules/common/widgets/AppWindowRules.qml:386-521`
- Modify: `modules/common/Config.qml:286-292`
- Modify: `translations/en_US.json:2013-2016`
- Test: `tests/shell-tests/tst_app_window_rules.qml`

**Interfaces:**
- Consumes: `WindowMode.ruleEnabled(rule) -> bool` from Task 1.
- Produces: rule objects in `AppWindowRules.snapshot()` / `configSnapshot()` with an `enabled: bool` field; model role `enabled`; `entryEnabled` on the delegate.

- [ ] **Step 1: Write failing tests in `tests/shell-tests/tst_app_window_rules.qml`**

```qml
function test_a_new_rule_defaults_to_enabled() {
    const rules = testCase.rulesInstance;
    rules.addEntry();
    const index = rules.snapshot().length - 1;
    try {
        compare(rules.snapshot()[index].enabled, true);
    } finally {
        rules.removeEntry(index);
    }
}

function test_the_enabled_field_survives_a_snapshot_round_trip() {
    const rules = testCase.rulesInstance;
    rules.addEntry();
    const index = rules.snapshot().length - 1;
    try {
        rules.setField(index, "winClass", "zen");
        rules.setField(index, "enabled", false);
        compare(rules.snapshot()[index].enabled, false);
        compare(rules.configSnapshot()[index].enabled, false);
        compare(rules.configSnapshot()[index].class, "zen");
        rules.setField(index, "enabled", true);
        compare(rules.configSnapshot()[index].enabled, true);
    } finally {
        rules.removeEntry(index);
    }
    compare(JSON.stringify(rules.snapshot()), JSON.stringify(rules.configSnapshot()));
}

function test_an_old_rule_without_enabled_loads_as_enabled() {
    const rules = testCase.rulesInstance;
    const original = Config.options.hyprland.windowMode.appRules;
    try {
        Config.options.hyprland.windowMode.appRules = [{ "class": "legacy", "mode": "stacking" }];
        rules.loadFromConfig();
        compare(rules.snapshot()[0].enabled, true);
        compare(rules.configSnapshot()[0].enabled, true);
    } finally {
        Config.options.hyprland.windowMode.appRules = original;
        rules.loadFromConfig();
    }
}

function test_a_disabled_rule_shows_a_disabled_badge() {
    const rules = testCase.rulesInstance;
    rules.addEntry();
    const index = rules.snapshot().length - 1;
    try {
        rules.setField(index, "enabled", false);
        const badges = [];
        findObjects(rules, obj => obj.text === "Disabled", badges);
        compare(badges.length, 1);
    } finally {
        rules.removeEntry(index);
    }
}
```

- [ ] **Step 2: Run the hosted tests and confirm the new tests fail**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT` with `failed>0`; failures name the new enabled-status tests.

- [ ] **Step 3: Plumb `enabled` through the rule model in `modules/common/widgets/AppWindowRules.qml`**

In `snapshot()` add `"enabled": entry.enabled === true`; in `configSnapshot()` add `"enabled": WindowMode.ruleEnabled(rule)`; in `loadFromConfig()` append `"enabled": rule.enabled === true`; in `addEntry()` append `"enabled": true`. Add `readonly property bool entryEnabled: model.enabled === true` to the delegate.

- [ ] **Step 4: Add the switch and collapsed-list state in `modules/common/widgets/AppWindowRules.qml`**

Put a `ConfigSwitch` first inside the detail `GroupedList`: icon `toggle_on`, text `Translation.tr("Enabled")`, checked from `entryEnabled`, committing via `root.setField(index, "enabled", checked)`, and a tooltip with the text from the translation file. In the header, use a subdued text colour and a `disabled` badge text `Translation.tr("Disabled")` in place of the mode badge when `!entryEnabled`; keep the pin icon and its tooltip working when enabled, and make the header tooltip show the disabled explanation when off.

- [ ] **Step 5: Update `modules/common/Config.qml` and `translations/en_US.json`**

Extend the `appRules` comment with `{ ..., enabled }` and state that `enabled: false` keeps the rule saved but inactive. Add the new English strings used in Step 4 (`"Enabled"`, `"Disabled"`, and the disabled explanation) next to the existing Pin strings, keeping the existing key/value format.

- [ ] **Step 6: Run the hosted tests and confirm they pass**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT passed=<n> failed=0` with the new tests included.

- [ ] **Step 7: Commit**

```bash
cd /mnt/Other/THEMES/end4-pC
git add modules/common/widgets/AppWindowRules.qml modules/common/Config.qml translations/en_US.json tests/shell-tests/tst_app_window_rules.qml
git commit -m "feat(settings): add Enabled switch to app rules"
```

### Task 3: Verify and record the change

**Files:**
- Add: `docs/superpowers/specs/2026-12-02-app-rule-enabled-design.md`, `docs/superpowers/plans/2026-12-02-app-rule-enabled.md` (already written; commit here)

- [ ] **Step 1: Type-check the QML**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/qml-compile-check.sh`
Expected: no diagnostics for the files changed above.

- [ ] **Step 2: Run the full hosted test suite**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT passed=<n> failed=0`.

- [ ] **Step 3: Run the offline Python tests**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-python-tests.sh`
Expected: exit 0, no failures.

- [ ] **Step 4: Commit the design and plan**

```bash
cd /mnt/Other/THEMES/end4-pC
git add docs/superpowers/specs/2026-12-02-app-rule-enabled-design.md docs/superpowers/plans/2026-12-02-app-rule-enabled.md
git commit -m "docs: add app rule enabled status design and plan"
```
