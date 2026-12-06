# Mouse Click Highlight Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Settings switch and Super+Shift+H keybind that show a short PowerToys-style colored ripple at the pointer on every left/right click, without consuming the click.

**Architecture:** Two non-consuming Hyprland mouse binds and one toggle bind dispatch named QuickShell global shortcuts. A singleton service receives them, reads `hyprctl -j cursorpos`, and publishes position/button/sequence. A click-through top-layer PanelWindow on the pointer's monitor draws the ripple. One config option is the single source of truth for both toggle paths.

**Tech Stack:** QML/QtQuick, Quickshell `GlobalShortcut`/`Process`, Hyprland Lua keybind catalog (`defaults/hyprland/keybinds.json`), Python unittest + hosted shell tests.

**Spec:** `docs/superpowers/specs/2026-12-06-mouse-click-highlight-design.md`

## Global Constraints

- The effect is a **ripple on each click**; nothing is drawn between clicks.
- Both toggle paths (Settings switch and Super+Shift+H) flip the same option: `Config.options.overlay.mouseClickRipple` (bool, default `false`).
- Left click uses `Appearance.colors.colPrimary`; right click uses `colSecondary`. No hardcoded monitor names.
- `mouse:272` and `mouse:273` binds **must** be `non_consuming = true` so drags, context menus and `SUPER + mouse:272/273` still work.
- No new packages, no privileged input daemon, no input grab.
- Hook into existing managed keybind blocks; do not hand-edit generated Lua.

## Review Focus

- **Click must still reach the app** → static test pins `non_consuming = true` on both mouse binds, and the overlay's empty input `Region`.
- **Disabled state must do nothing** → hosted test asserts the service does not publish a click while the option is false.
- **Fast repeated clicks / duplicate button** → hosted test asserts `sequence` increases for every press and each button keeps its own color.
- **Pointer on the second monitor** → static + hosted test asserts the ripple window is selected by global cursor coordinates vs screen geometry, not by `Hyprland.focusedMonitor`.
- **Toggle keybind and Settings switch stay in sync** → hosted test asserts `toggle` flips the same option and the Settings switch writes that option.

---

### Task 1: Config option and Settings switch

**Files:**
- Modify: `modules/common/Config.qml:1093-1101` (overlay section)
- Modify: `modules/ii/settings/pages/ToolsConfig.qml` (Overlay section)
- Modify: `services/SettingsQuickControls.qml`
- Modify: `services/SettingsOptionCatalogData.qml`
- Modify: `translations/en_US.json`
- Test: `tests/test_mouse_click_highlight.py`

**Interfaces:**
- Produces: `Config.options.overlay.mouseClickRipple` (bool). Settings quick-control key `interface:Mouse click ripple`; catalog path `overlay.mouseClickRipple`.

- [ ] **Step 1: Write the failing test**

```python
def test_config_and_settings_toggle_share_one_option(self):
    config = (REPO / "modules/common/Config.qml").read_text()
    tools = (REPO / "modules/ii/settings/pages/ToolsConfig.qml").read_text()
    self.assertIn("property bool mouseClickRipple: false", config)
    self.assertIn("Config.options.overlay.mouseClickRipple", tools)
    self.assertIn("Mouse click ripple", (REPO / "translations/en_US.json").read_text())
```

- [ ] **Step 2: Run it and see it fail**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_mouse_click_highlight -v
```
Expected: FAIL (option/string missing).

- [ ] **Step 3: Implement the option and switch**
Add the bool to the `overlay` JsonObject with default `false`. Add a `ConfigSwitch` in ToolsConfig's existing Overlay `ContentSection`, writing that option. Add the quick-control entry, catalog entry and English string using the same patterns as neighbouring overlay toggles.

- [ ] **Step 4: Run the test and the settings audits**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_mouse_click_highlight tests.test_settings_pages_registry -v
```
Expected: PASS (the new test passes; existing audit file has a known pre-existing failure only if present on clean HEAD — record it if so).

- [ ] **Step 5: Commit**

```bash
git add modules/common/Config.qml modules/ii/settings/pages/ToolsConfig.qml services/SettingsQuickControls.qml services/SettingsOptionCatalogData.qml translations/en_US.json tests/test_mouse_click_highlight.py
git commit -m "feat(mouse-click): add settings toggle for click ripple"
```

### Task 2: Managed keybinds

**Files:**
- Modify: `defaults/hyprland/keybinds.json`
- Test: extend `tests/test_mouse_click_highlight.py`

**Interfaces:**
- Consumes: global shortcut names from Task 3 (`quickshell:mouseClickRipple:left|right|toggle`).
- Produces: bind ids `mouse-click-highlight-left`, `mouse-click-highlight-right`, `mouse-click-highlight-toggle`; generated Lua contains `hl.bind("mouse:272", ... { non_consuming = true, ... })` etc.

- [ ] **Step 1: Write the failing tests**
  - `test_both_mouse_binds_are_non_consuming`: catalog has entries for `mouse:272` and `mouse:273` with `options["non_consuming"] is True`.
  - `test_toggle_bind_is_super_shift_h`: catalog has `SUPER + SHIFT + H` dispatching `quickshell:mouseClickRipple:toggle`.
  - `test_generated_code_has_no_monitor_names`: generated code for the three ids contains no `DP-`/`eDP-`/`HDMI-` strings.

- [ ] **Step 2: Run them and watch them fail**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_mouse_click_highlight -v
```
Expected: FAIL on the new assertions.

- [ ] **Step 3: Add the catalog entries**
Use the existing catalog schema (`id`, `source`, `category: "Utilities"`, `combo`, `description`, `options`, `dispatch` kind `global`, `code`). Set `options = {"non_consuming": true}` for both mouse binds; leave `release`/`repeat` off so every press emits one ripple. The toggle bind uses `dispatch.global` with the `:toggle` shortcut. Keep ids stable and unique.

- [ ] **Step 4: Regenerate and verify**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 scripts/hyprland/generate_keybinds.py --catalog defaults/hyprland/keybinds.json --main-out /tmp/opencode/kb-main.lua --custom-out /tmp/opencode/kb-custom.lua --commands-out /tmp/opencode/kb-commands.json && python3 -m unittest tests.test_mouse_click_highlight -v
```
Expected: PASS; generated Lua includes both `non_consuming` mouse binds and the toggle.

- [ ] **Step 5: Commit**

```bash
git add defaults/hyprland/keybinds.json tests/test_mouse_click_highlight.py
git commit -m "feat(mouse-click): add non-consuming click binds and toggle keybind"
```

### Task 3: Service singleton

**Files:**
- Create: `services/MouseClickHighlight.qml`
- Create: `tests/shell-tests/services/MouseClickHighlight.qml` (harness mirror)
- Create: `tests/shell-tests/tst_mouse_click_highlight.qml`
- Modify: `tests/shell-tests/shell.qml` (register test file)
- Test: extend `tests/test_mouse_click_highlight.py` + hosted shell test

**Interfaces:**
- Produces: `MouseClickHighlight.sequence: int`, `MouseClickHighlight.button: string`, `MouseClickHighlight.position: var ({x: real, y: real})`, `MouseClickHighlight.lastClickAt: int`, and a `toggle()` function that flips the config option.

- [ ] **Step 1: Write the failing tests**
  - Hosted `tst_mouse_click_highlight.qml`: with the option false, `activate("left")` leaves `sequence === 0`; with it true, two `activate("left")` calls increase sequence twice; `activate("toggle")` flips the option.
  - Python static: service registers exactly the three global shortcut names and uses `["hyprctl", "-j", "cursorpos"]`.

- [ ] **Step 2: Run them and watch them fail**

```bash
cd /mnt/Other/THEMES/end4-pC && QUICKSHELL_TEST_FILES=tst_mouse_click_highlight.qml SHELL_TEST_TIMEOUT_SECONDS=60 bash tests/run-shell-tests.sh
```
Expected: FAIL (service missing).

- [ ] **Step 3: Implement the service**
`pragma Singleton`; `readonly property bool enabled: Config.options.overlay.mouseClickRipple ?? false`; `Process` with `command: ["hyprctl", "-j", "cursorpos"]`, `StdioCollector` parsing `{x,y}` with safe defaults; `function activate(button: string)` that no-ops while disabled, otherwise queries the cursor and increments `sequence` after the reply; `function toggle()` writes `!Config.options.overlay.mouseClickRipple`. Register three `CompositorGlobalShortcut`s named `mouseClickRipple:left`, `mouseClickRipple:right`, `mouseClickRipple:toggle` (use the same pattern as `DesktopUtilities.qml:121-125`). Mirror the file into `tests/shell-tests/services/` and register the test in `shell.qml`.

- [ ] **Step 4: Run the hosted test and Python test**

```bash
cd /mnt/Other/THEMES/end4-pC && QUICKSHELL_TEST_FILES=tst_mouse_click_highlight.qml SHELL_TEST_TIMEOUT_SECONDS=60 bash tests/run-shell-tests.sh && python3 -m unittest tests.test_mouse_click_highlight -v
```
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add services/MouseClickHighlight.qml tests/shell-tests/services/MouseClickHighlight.qml tests/shell-tests/tst_mouse_click_highlight.qml tests/shell-tests/shell.qml tests/test_mouse_click_highlight.py
git commit -m "feat(mouse-click): add click highlight service and tests"
```

### Task 4: Ripple overlay in both panel families

**Files:**
- Create: `modules/ii/utilities/MouseClickRipple.qml`
- Modify: `panelFamilies/IllogicalImpulseFamily.qml` and `panelFamilies/WaffleFamily.qml`
- Test: extend `tests/test_mouse_click_highlight.py`

**Interfaces:**
- Consumes: `MouseClickHighlight.position`, `.button`, `.sequence`, `.enabled` from Task 3.

- [ ] **Step 1: Write the failing tests**
  - `test_overlay_is_click_through`: new file contains `mask: Region { item: null }`, `WlrLayershell.keyboardFocus: WlrKeyboardFocus.None`, and `WlrLayershell.layer: WlrLayer.Overlay` (or Top).
  - `test_overlay_uses_global_coordinates_and_both_colors`: file references `screen.x`/`screen.y` offsets and both `colPrimary`/`colSecondary`.
  - `test_both_families_load_the_overlay`: each family file contains `PanelLoader { component: MouseClickRipple`.

- [ ] **Step 2: Run them and watch them fail**

```bash
cd /mnt/Other/THEMES/end4-pC && python3 -m unittest tests.test_mouse_click_highlight -v
```
Expected: FAIL.

- [ ] **Step 3: Implement the overlay**
Mirror `FindMouseOverlay.qml`'s `Variants { model: Quickshell.screens; Loader { active: MouseClickHighlight.enabled; sourceComponent: PanelWindow { ... } } }`. Compute `localX = position.x - (screen.x ?? 0)`, same for Y; show the ripple only on the screen whose bounds contain it. Draw one `Rectangle` per click (or a `Repeater` of up to 4 recent sequences): ring border in the button color, animation from radius ~12 px to ~60 px and opacity 1 → 0 over 480 ms, restarted on each new `sequence`. Use `exclusiveZone: 0`, `ExclusionMode.Ignore`, transparent color and empty input `Region`. Add the component to both panel families next to `FindMouseOverlay`.

- [ ] **Step 4: Run compile + tests**

```bash
cd /mnt/Other/THEMES/end4-pC && ./tests/qml-compile-check.sh && python3 -m unittest tests.test_mouse_click_highlight -v
```
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add modules/ii/utilities/MouseClickRipple.qml panelFamilies/IllogicalImpulseFamily.qml panelFamilies/WaffleFamily.qml tests/test_mouse_click_highlight.py
git commit -m "feat(mouse-click): draw click-through ripple on the pointer's monitor"
```

### Task 5: Documentation and live verification

**Files:**
- Modify: `README.md`
- Modify: `docs/superpowers/specs/2026-12-06-mouse-click-highlight-design.md` (record final constants and any ruling)

- [ ] **Step 1: Document the feature** in README under the desktop-utilities section: toggle in Settings → Tools → Overlay, Super+Shift+H keybind, left/right colors, and that clicks are not consumed.

- [ ] **Step 2: Run all gates**

```bash
cd /mnt/Other/THEMES/end4-pC
bash tests/run-python-tests.sh
bash tests/run-shell-tests.sh
bash tests/test-gen-qs-modules.sh
bash tests/test_qml_compile_check.sh
```
Expected: the full Python suite has only the pre-existing baseline failures; hosted shell tests pass; module generation and QML compile pass.

- [ ] **Step 3: Live check**
Run `./sync.sh --force` (or `--no-reload` then restart the shell). Enable the toggle in Settings, click on the desktop and inside an app, confirm the click still acts on the app and a ring appears in the correct color; move the pointer to the second monitor and repeat; press Super+Shift+H and confirm rings stop.

- [ ] **Step 4: Commit**

```bash
git add README.md docs/superpowers/specs/2026-12-06-mouse-click-highlight-design.md
git commit -m "docs(mouse-click): document click ripple toggle and keybind"
```
