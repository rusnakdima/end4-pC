# App rule header toggle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put the app rule on/off switch on the collapsed rule header, clickable without expanding the card.

**Architecture:** Add a `StyledSwitch` as a sibling of the header's expand button, bound to the existing `enabled` rule field. The duplicate switch in the expanded panel is removed. All rule effects, persistence, and legacy defaults stay untouched.

**Tech Stack:** QuickShell / QML 6, QtTest hosted in a live shell.

**Spec:** `docs/superpowers/specs/2026-12-02-app-rule-header-toggle-design.md`

## Global Constraints

- The switch must not expand or collapse the card when clicked.
- Clicking it writes the same saved `enabled` field as before; no new config field.
- No new translation strings; the English key count stays 2016.
- Commit each task separately.

## Review Focus

- A switch click must not also toggle `expanded` — pinned by the header test.
- The switch must reflect external config changes (including legacy rules) — pinned by the existing legacy test plus the new checked assertion.
- Two clicks must restore the original value — pinned by the round-trip assertions in the header test.
- A rule parked via the header must stop taking effect — already pinned by `tst_window_mode.qml` disabled-rule tests; no new test needed.
- The expanded panel must no longer contain a second Enabled switch — pinned by a count assertion in the header test.

---

### Task 1: Header switch and hosted test

**Files:**
- Modify: `modules/common/widgets/AppWindowRules.qml:244-354`, `modules/common/widgets/AppWindowRules.qml:416-432`
- Test: `tests/shell-tests/tst_app_window_rules.qml`

**Interfaces:**
- Consumes: `root.setField(index, "enabled", value)` and delegate role `entryEnabled` (already present).
- Produces: header switch with `objectName: "ruleEnabledSwitch-" + index`, delegate with `objectName: "ruleCard-" + index`.

- [ ] **Step 1: Write the failing test in `tests/shell-tests/tst_app_window_rules.qml`**

```qml
function test_the_header_switch_toggles_a_rule_without_expanding_it() {
    const rules = testCase.rulesInstance;
    rules.addEntry();
    const index = rules.snapshot().length - 1;
    try {
        const switches = [];
        findObjects(rules, obj => obj.objectName === "ruleEnabledSwitch-" + index, switches);
        const uniqueSwitches = Array.from(new Set(switches));
        compare(uniqueSwitches.length, 1);
        const toggle = uniqueSwitches[0];
        compare(toggle.checked, true);

        const oldSwitches = [];
        findObjects(rules, obj => obj.text === "Enabled", oldSwitches);
        compare(oldSwitches.length, 0);

        const cards = [];
        findObjects(rules, obj => obj.objectName === "ruleCard-" + index, cards);
        const uniqueCards = Array.from(new Set(cards));
        compare(uniqueCards.length, 1);
        // What matters is that the click does not change the expanded state,
        // whatever it was when the card was created.
        const wasExpanded = uniqueCards[0].expanded;

        toggle.click();
        compare(rules.snapshot()[index].enabled, false);
        compare(rules.configSnapshot()[index].enabled, false);
        compare(uniqueCards[0].expanded, wasExpanded);

        toggle.click();
        compare(rules.snapshot()[index].enabled, true);
    } finally {
        rules.removeEntry(index);
    }
}
```

- [ ] **Step 2: Run the focused test and confirm it fails**

Run: `cd /mnt/Other/THEMES/end4-pC && QUICKSHELL_TEST_FILES=tst_app_window_rules.qml timeout 60 qs -p tests/shell-tests`
Expected: the new test fails because no header switch exists.

- [ ] **Step 3: Add the header switch in `modules/common/widgets/AppWindowRules.qml`**

In `headerRow`, between `headerButton` and the delete `RippleButton`, add a `StyledSwitch` with `objectName: "ruleEnabledSwitch"`, `checked: entryItem.entryEnabled`, `onClicked: root.setField(index, "enabled", checked)`, and a `StyledToolTip` using `Translation.tr("A rule that is off stays saved, but does not affect any window until you switch it back on.")`. Set `objectName: "ruleCard"` on the delegate. Keep the expand button and its tooltip unchanged.

- [ ] **Step 4: Remove the expanded-panel switch**

Delete the `ConfigSwitch` "Enabled" block from the detail `GroupedList` (the block beginning with the comment about the switch belonging to the rule as a whole).

- [ ] **Step 5: Run the focused test and confirm it passes**

Run: `cd /mnt/Other/THEMES/end4-pC && QUICKSHELL_TEST_FILES=tst_app_window_rules.qml timeout 60 qs -p tests/shell-tests`
Expected: `TESTFILE tst_app_window_rules.qml passed=<n> failed=0`.

- [ ] **Step 6: Commit**

```bash
cd /mnt/Other/THEMES/end4-pC
git add modules/common/widgets/AppWindowRules.qml tests/shell-tests/tst_app_window_rules.qml
git commit -m "feat(settings): move app rule on/off switch to card header"
```

### Task 2: Verify and record

**Files:**
- Add (already written): `docs/superpowers/specs/2026-12-02-app-rule-header-toggle-design.md`, `docs/superpowers/plans/2026-12-02-app-rule-header-toggle.md`

- [ ] **Step 1: Type-check the changed QML**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/qml-compile-check.sh modules/common/widgets/AppWindowRules.qml`
Expected: no diagnostics for that file.

- [ ] **Step 2: Run the full hosted suite**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-shell-tests.sh`
Expected: the rule, window-mode, window-controls and translation files green; report any unrelated baseline failures by name.

- [ ] **Step 3: Run the Python tests**

Run: `cd /mnt/Other/THEMES/end4-pC && ./tests/run-python-tests.sh`
Expected: exit 0, or report any unrelated baseline failure by name.

- [ ] **Step 4: Commit the design and plan**

```bash
cd /mnt/Other/THEMES/end4-pC
git add docs/superpowers/specs/2026-12-02-app-rule-header-toggle-design.md docs/superpowers/plans/2026-12-02-app-rule-header-toggle.md
git commit -m "docs: add app rule header toggle design and plan"
```
