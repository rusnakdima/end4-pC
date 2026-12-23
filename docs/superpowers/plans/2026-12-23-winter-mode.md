# Winter Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A "winter mode" for end4-pC: a bar util button toggles falling snow over every monitor, macOS-style.

**Architecture:** A persistent boolean (`Persistent.states.winter.enable`) drives (a) a click-through, per-monitor `PanelWindow` overlay at the top layer that renders a `QtQuick.Particles` snow system, and (b) a snowflake util button in the bar. Visibility of the button is a normal config option mirrored in Settings → Tools and the quick settings panel.

**Tech Stack:** Quickshell (QML), QtQuick.Particles, JsonAdapter config layers (`Config.qml` → generated `defaults/system-config.json` → user overrides), Python `unittest` contract tests.

**Spec:** The approved short design (2026-12-23, chat) is inlined under "Spec" below.

## Spec (approved short design)

- Toggle: util button in the bar (snowflake `ac_unit`) that lights up while winter mode is on. State persists across reloads/restarts. `bar.utilButtons.showWinterToggle` (default `true`) controls the button, with a Settings → Tools switch and a quick-settings entry. IPC `winter toggle` for keybinds.
- Snow: transparent, click-through (`mask: Region { item: null }`), per-monitor overlay at `WlrLayer.Overlay`, only instantiated while enabled. Soft white flakes from the top edge, mixed sizes/speeds, gentle sway, fading in/out.
- Not in v1: frost tint, colder theme colors, snow behind windows, hide-when-fullscreen.

## Global Constraints

- Overlay windows must never take focus or input: `WlrLayershell.keyboardFocus: WlrKeyboardFocus.None`, `mask: Region { item: null }`.
- Assets are referenced through `Quickshell.shellPath("assets/...")`, never relative paths.
- `defaults/system-config.json` is generated: edit `Config.qml`, then run `python3 scripts/generate-system-config.py`. Never hand-edit the JSON.
- `docs/settings-search-catalog.md` is generated: run `python3 scripts/generate-settings-option-catalog.py` after changing settings pages.
- Colors/sizes that have an `Appearance` token use the token. Snow is deliberately white in both modes (documented exception).
- The legacy (non-material) bar variant ships next to the M3 one, like every other util button.
- Commit after every task.

## Review Focus

- Click-through: the snow overlay must never capture a click or a key while it is on.
- Persistence: winter mode survives a shell reload/restart; the button stays visible while it is on even if the config hides it.
- Idle cost: no particle system runs while winter mode is off (Loader deactivated).
- Multi-monitor: one emitter per screen, sized to that screen; no flake drawn on the wrong screen.
- Config sync: `showWinterToggle` exists in `Config.qml`, the generated defaults JSON, the Tools switch and the quick controls.

---

### Task 1: Winter state + snow overlay

**Files:**
- Modify: `modules/common/Persistent.qml` (add `winter` block after `record`)
- Create: `assets/icons/snowflake-symbolic.svg`
- Create: `modules/ii/utilities/WinterSnow.qml`
- Modify: `panelFamilies/IllogicalImpulseFamily.qml`, `panelFamilies/WaffleFamily.qml`
- Test: `tests/test_winter_mode.py` (new)

**Interfaces:**
- Produces: `Persistent.states.winter.enable: bool` (persisted, default `false`).
- Produces: `WinterSnow` component in `qs.modules.ii.utilities` (zero-size `Scope`, instantiated by `PanelLoader`).

- [ ] **Step 1: Write the failing test**

```python
#!/usr/bin/env python3
"""Static contract tests for winter mode."""

import re
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def source(rel):
    return (REPO / rel).read_text(encoding="utf-8")


class WinterStateTest(unittest.TestCase):
    def test_persistent_state_exists(self):
        text = source("modules/common/Persistent.qml")
        block = re.search(r"property JsonObject winter: JsonObject \{(.*?)\n            \}", text, re.S)
        self.assertIsNotNone(block)
        self.assertIn("property bool enable: false", block.group(1))


class WinterOverlayTest(unittest.TestCase):
    def overlay(self):
        return source("modules/ii/utilities/WinterSnow.qml")

    def test_overlay_is_click_through(self):
        text = self.overlay()
        for needle in ("mask: Region { item: null }",
                       "WlrLayershell.keyboardFocus: WlrKeyboardFocus.None",
                       "WlrLayershell.layer: WlrLayer.Overlay"):
            self.assertIn(needle, text)

    def test_overlay_only_exists_while_winter_is_on(self):
        text = self.overlay()
        self.assertIn("active: Persistent.states.winter.enable", text)
        self.assertIn("ParticleSystem", text)
        self.assertIn("ImageParticle", text)

    def test_overlay_covers_every_screen(self):
        self.assertIn("model: Quickshell.screens", self.overlay())

    def test_overlay_uses_the_snowflake_asset(self):
        self.assertIn("assets/icons/snowflake-symbolic.svg", self.overlay())

    def test_both_families_load_the_overlay(self):
        for family in ("panelFamilies/IllogicalImpulseFamily.qml",
                       "panelFamilies/WaffleFamily.qml"):
            self.assertIn("PanelLoader { component: WinterSnow", source(family))


if __name__ == "__main__":
    unittest.main()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 tests/test_winter_mode.py -v`
Expected: FAIL (`winter` block not found; `WinterSnow.qml` missing).

- [ ] **Step 3: Add the persisted state in `modules/common/Persistent.qml`**

After the `record` block:

```qml
            // Winter mode (falling-snow overlay). Kept in the session state
            // so a shell reload or restart does not stop the snow.
            property JsonObject winter: JsonObject {
                property bool enable: false
            }
```

- [ ] **Step 4: Create `assets/icons/snowflake-symbolic.svg`**

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24">
  <g stroke="#ffffff" stroke-width="1.6" stroke-linecap="round" fill="none">
    <path d="M12 2v20"/>
    <path d="M3.34 7l17.32 10"/>
    <path d="M20.66 7L3.34 17"/>
    <path d="M12 5.2L9.6 2.8M12 5.2l2.4-2.4"/>
    <path d="M12 18.8l-2.4 2.4M12 18.8l2.4 2.4"/>
    <path d="M6.1 9.25L3.7 6.85M6.1 9.25L3.7 11.65"/>
    <path d="M17.9 14.75l2.4 2.4M17.9 14.75l2.4-2.4"/>
    <path d="M6.1 14.75l-2.4 2.4M6.1 14.75l-2.4-2.4"/>
    <path d="M17.9 9.25l2.4-2.4M17.9 9.25l2.4 2.4"/>
  </g>
</svg>
```

- [ ] **Step 5: Create `modules/ii/utilities/WinterSnow.qml`**

```qml
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Particles
import Quickshell
import Quickshell.Wayland
import qs.modules.common

/** Falling snow over every monitor while winter mode is on. */
Scope {
    id: root

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: snowLoader
            required property var modelData
            active: Persistent.states.winter.enable

            sourceComponent: PanelWindow {
                id: window

                screen: snowLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:winterSnow"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                mask: Region { item: null }

                ParticleSystem {
                    id: snow
                    anchors.fill: parent
                    running: Persistent.states.winter.enable
                }

                Emitter {
                    system: snow
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                    }
                    height: 1
                    emitRate: 12
                    lifeSpan: 12000
                    lifeSpanVariation: 4000
                    size: 10
                    sizeVariation: 8
                    velocity: AngleDirection {
                        angle: 90
                        angleVariation: 10
                        magnitude: 70
                        magnitudeVariation: 30
                    }
                    acceleration: PointDirection {
                        y: 6
                        yVariation: 6
                    }
                }

                // Slow sideways drift, so flakes sway instead of falling straight.
                Wander {
                    system: snow
                    xVariance: 60
                    pace: 700
                }

                ImageParticle {
                    system: snow
                    source: Quickshell.shellPath("assets/icons/snowflake-symbolic.svg")
                    // Snow stays white in both light and dark mode.
                    color: "#ffffff"
                    opacity: 0.85
                    opacityVariation: 0.35
                    autoRotation: true
                    rotationVariation: 180
                    rotationVelocityVariation: 20
                    // Fade in, hold, fade out over the particle's life.
                    opacityTable: [0, 1, 1, 0]
                    sizeTable: [0.5, 1, 1]
                }
            }
        }
    }
}
```

- [ ] **Step 6: Register the overlay in both families**

In `panelFamilies/IllogicalImpulseFamily.qml`, next to `MouseClickRipple`:

```qml
    PanelLoader { component: WinterSnow {} }
```

Same line in `panelFamilies/WaffleFamily.qml` (it already imports `qs.modules.ii.utilities`).

- [ ] **Step 7: Run test to verify it passes**

Run: `python3 tests/test_winter_mode.py -v`
Expected: PASS (6 tests).

- [ ] **Step 8: Compile-check the changed QML**

Run: `./tests/qml-compile-check.sh --quick modules/ii/utilities/WinterSnow.qml panelFamilies/ modules/common/Persistent.qml`
Expected: `PASS: the QML compiles` (warnings that only exist at runtime are filtered by the script).

- [ ] **Step 9: Commit**

```bash
git add assets/icons/snowflake-symbolic.svg modules/ii/utilities/WinterSnow.qml panelFamilies/IllogicalImpulseFamily.qml panelFamilies/WaffleFamily.qml modules/common/Persistent.qml tests/test_winter_mode.py
git commit -m "feat(winter): snow overlay and persistent winter state"
```

---

### Task 2: Config option and settings surfaces

**Files:**
- Modify: `modules/common/Config.qml` (`bar.utilButtons`)
- Regenerate: `defaults/system-config.json`
- Modify: `modules/ii/settings/pages/ToolsConfig.qml` (switch after "Wallpapers Toggle")
- Modify: `services/SettingsQuickControls.qml` (entry after `tools:Wallpapers Toggle`)
- Modify: `translations/en_US.json` (new string)
- Regenerate: `docs/settings-search-catalog.md`
- Test: `tests/test_winter_mode.py` (add `WinterConfigTest`)

**Interfaces:**
- Produces: `Config.options.bar.utilButtons.showWinterToggle: bool` (default `true`), consumed by Task 3's button loader.

- [ ] **Step 1: Write the failing test**

```python
class WinterConfigTest(unittest.TestCase):
    def test_config_and_defaults_share_the_option(self):
        import json
        self.assertIn("property bool showWinterToggle: true", source("modules/common/Config.qml"))
        self.assertIs(json.loads(source("defaults/system-config.json"))
                      ["bar"]["utilButtons"]["showWinterToggle"], True)

    def test_every_settings_surface_exposes_the_option(self):
        self.assertIn("barOptions.utilButtons.showWinterToggle",
                      source("modules/ii/settings/pages/ToolsConfig.qml"))
        self.assertIn('"tools:Winter mode": root.optionSwitch("bar.utilButtons.showWinterToggle")',
                      source("services/SettingsQuickControls.qml"))

    def test_label_is_translated(self):
        self.assertIn('"Winter mode": "Winter mode"', source("translations/en_US.json"))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 tests/test_winter_mode.py -v`
Expected: the three `WinterConfigTest` cases FAIL, the rest pass.

- [ ] **Step 3: Add the option to `modules/common/Config.qml`**

In `bar.utilButtons`, after `showPerformanceProfileToggle`:

```qml
                    property bool showWinterToggle: true
```

- [ ] **Step 4: Regenerate the defaults**

Run: `python3 scripts/generate-system-config.py`
Expected: `wrote defaults/system-config.json (...)` and a `git diff` that only adds `"showWinterToggle": true`.

- [ ] **Step 5: Add the Settings switch**

In `modules/ii/settings/pages/ToolsConfig.qml`, after the "Wallpapers Toggle" `ConfigSwitch`:

```qml
                    ConfigSwitch {
                        Layout.fillWidth: true
                        buttonIcon: "ac_unit"
                        text: Translation.tr("Winter mode")
                        checked: barOptions.utilButtons.showWinterToggle
                        onCheckedChanged: { barOptions.utilButtons.showWinterToggle = checked }
                    }
```

- [ ] **Step 6: Add the quick-settings entry**

In `services/SettingsQuickControls.qml`, after `tools:Wallpapers Toggle`:

```qml
        "tools:Winter mode": root.optionSwitch("bar.utilButtons.showWinterToggle"),
```

- [ ] **Step 7: Add the translation string**

In `translations/en_US.json`, following the file's existing grouping (the flat map where `"Mouse click ripple"` lives, and the Tools section where `"Wallpapers Toggle"` lives):

```json
"Winter mode": "Winter mode"
```

- [ ] **Step 8: Regenerate and check the settings catalog**

Run: `python3 scripts/generate-settings-option-catalog.py && python3 scripts/generate-settings-option-catalog.py --check`
Expected: `wrote N entries ...` then no output (check passes).

- [ ] **Step 9: Run test to verify it passes**

Run: `python3 tests/test_winter_mode.py -v`
Expected: PASS (9 tests).

- [ ] **Step 10: Compile-check**

Run: `./tests/qml-compile-check.sh --quick modules/common/Config.qml modules/ii/settings/pages/ToolsConfig.qml services/SettingsQuickControls.qml`
Expected: `PASS: the QML compiles`.

- [ ] **Step 11: Commit**

```bash
git add modules/common/Config.qml defaults/system-config.json modules/ii/settings/pages/ToolsConfig.qml services/SettingsQuickControls.qml translations/en_US.json docs/settings-search-catalog.md tests/test_winter_mode.py
git commit -m "feat(winter): config option and settings surfaces for the winter button"
```

---

### Task 3: Bar util button

**Files:**
- Modify: `modules/ii/bar/UtilButtons.qml` (new loader after the performance-profile one)
- Test: `tests/test_winter_mode.py` (add `WinterToggleTest`)

**Interfaces:**
- Consumes: `Persistent.states.winter.enable` (Task 1) and `Config.options.bar.utilButtons.showWinterToggle` (Task 2).
- Produces: bar button toggling winter mode, visible while the config shows it OR winter mode is on.

- [ ] **Step 1: Write the failing test**

```python
class WinterToggleTest(unittest.TestCase):
    def buttons(self):
        return source("modules/ii/bar/UtilButtons.qml")

    def test_button_toggles_the_persistent_state(self):
        text = self.buttons()
        self.assertIn("Persistent.states.winter.enable = !Persistent.states.winter.enable", text)
        self.assertIn('iconText: "ac_unit"', text)

    def test_button_stays_visible_while_winter_is_on(self):
        self.assertIn("Config.options.bar.utilButtons.showWinterToggle || Persistent.states.winter.enable",
                      self.buttons())

    def test_legacy_variant_exists(self):
        self.assertIn("legacyWinter", self.buttons())
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 tests/test_winter_mode.py -v`
Expected: the three `WinterToggleTest` cases FAIL, the rest pass.

- [ ] **Step 3: Add the loader and both variants in `modules/ii/bar/UtilButtons.qml`**

After the performance-profile loader, following the existing M3/legacy pattern:

```qml
        Loader {
            active: Config.options.bar.utilButtons.showWinterToggle || Persistent.states.winter.enable
            visible: active
            sourceComponent: isMaterial ? winterM3 : legacyWinter
        }
        Component {
            id: winterM3
            UtilButton {
                iconText: "ac_unit"
                forceHovered: Persistent.states.winter.enable
                onClicked: Persistent.states.winter.enable = !Persistent.states.winter.enable
            }
        }
        Component {
            id: legacyWinter
            CircleUtilButton {
                colBackground: Persistent.states.winter.enable ? Appearance.colors.colPrimaryContainer : "transparent"
                buttonRadius: Persistent.states.winter.enable ? Appearance.rounding.normal : implicitHeight / 2
                onClicked: Persistent.states.winter.enable = !Persistent.states.winter.enable

                Behavior on colBackground { ColorAnimation { duration: 200 } }
                Behavior on buttonRadius { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                MaterialSymbol {
                    horizontalAlignment: Qt.AlignHCenter
                    fill: Persistent.states.winter.enable ? 1 : 0
                    text: "ac_unit"
                    iconSize: Appearance.font.pixelSize.large
                    color: Persistent.states.winter.enable ? Appearance.colors.colPrimary : root.contentColor
                    Behavior on color { ColorAnimation { duration: 200 } }
                }
            }
        }
```

- [ ] **Step 4: Run test to verify it passes**

Run: `python3 tests/test_winter_mode.py -v`
Expected: PASS (12 tests).

- [ ] **Step 5: Compile-check**

Run: `./tests/qml-compile-check.sh --quick modules/ii/bar/UtilButtons.qml`
Expected: `PASS: the QML compiles`.

- [ ] **Step 6: Commit**

```bash
git add modules/ii/bar/UtilButtons.qml tests/test_winter_mode.py
git commit -m "feat(winter): snowflake util button toggling winter mode"
```

---

### Task 4: IPC toggle + full verification

**Files:**
- Modify: `GlobalStates.qml` (new `IpcHandler` next to `background`)
- Test: `tests/test_winter_mode.py` (add `WinterIpcTest`)

**Interfaces:**
- Consumes: `Persistent.states.winter.enable` (Task 1).
- Produces: `qs ipc call winter toggle`.

- [ ] **Step 1: Write the failing test**

```python
class WinterIpcTest(unittest.TestCase):
    def test_ipc_toggle_exists(self):
        text = source("GlobalStates.qml")
        block = re.search(r'target: "winter"(.*?\n    \})', text, re.S)
        self.assertIsNotNone(block)
        self.assertIn("Persistent.states.winter.enable = !Persistent.states.winter.enable",
                      block.group(1))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `python3 tests/test_winter_mode.py -v`
Expected: `WinterIpcTest` FAILS, the rest pass.

- [ ] **Step 3: Add the handler in `GlobalStates.qml`**

After the `background` IpcHandler:

```qml
    IpcHandler {
        target: "winter"
        function toggle(): void {
            Persistent.states.winter.enable = !Persistent.states.winter.enable
        }
    }
```

- [ ] **Step 4: Run test to verify it passes**

Run: `python3 tests/test_winter_mode.py -v`
Expected: PASS (13 tests).

- [ ] **Step 5: Full offline verification**

Run: `./tests/qml-compile-check.sh`
Expected: `PASS: the QML compiles` for the whole config.
Run: `python3 -m unittest discover -s tests -p 'test_*.py' 2>&1 | tail -5`
Expected: `OK` (or the same pre-existing environment failures as the baseline, nothing new).

- [ ] **Step 6: Hosted shell tests in the live session**

Run: `./tests/run-shell-tests.sh`
Expected: `SHELL_TEST_RESULT passed=... failed=0 ...` (a live Hyprland session is available).

- [ ] **Step 7: Deploy and reload so the user sees the snow**

Run: `./sync.sh` then reload the shell (the Reload popup / `GlobalStates.requestShellReload` path).
Expected: the snowflake util button appears in the bar; clicking it starts the snow and survives a reload.

- [ ] **Step 8: Commit**

```bash
git add GlobalStates.qml tests/test_winter_mode.py
git commit -m "feat(winter): ipc toggle for winter mode"
```
