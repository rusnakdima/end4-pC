# Tests

The standard gates are the Python backend tests, the QML unit + hosted shell
tests, the QML compile/lint check, and the functional coverage audit.

## Run everything

```sh
./tests/run-all.sh
```

Requirements: `qs` (Quickshell), Qt 6 `qmltestrunner` and `qmllint`
(`/usr/lib/qt6/bin`), and `python3`. The hosted QML suite also needs a live
Wayland session; `WAYLAND_DISPLAY` is detected from `XDG_RUNTIME_DIR` when it
is not set. Run it from the desktop session, not a bare TTY.

## Run one gate

```sh
./tests/run-python-tests.sh        # tests/test_*.py
./tests/run-qml-tests.sh           # qmltestrunner + hosted shell suite
./tests/run-shell-tests.sh         # hosted shell suite only
./tests/qml-compile-check.sh       # qmllint + duplicate/config/icon audits
./tests/functional-coverage.sh     # every logic-bearing QML unit has a test
```

`qml-compile-check.sh` also takes files, which is useful while editing:

```sh
./tests/qml-compile-check.sh --quick path/to/File.qml
```

To run one hosted QML test file:

```sh
QUICKSHELL_TEST_FILES=tst_settings_search.qml ./tests/run-shell-tests.sh
```

## Area-specific integration tests

`tests/test-*.sh` are not part of `run-all.sh`. They cover install, VNC, SDDM,
hardware (keyboard backlight), packaging and similar integration surfaces and
can modify the session or need root/network. Run the one for the area you
touched, for example:

```sh
bash tests/test_kbd_rgb.sh
bash tests/test_video_prefetch.sh
```

## IDE runners

### VS Code

The repository ships `.vscode/`:

- `Terminal > Run Task...`:
  - **Test: all** (`tests/run-all.sh`, the default test task)
  - Test: Python / QML + hosted / hosted shell only / QML compile / functional coverage
  - Test: current QML file / current Python file / current shell script
  - Run: shell from checkout (`scripts/run-shell-checkout.sh`; stop the live shell first)
- Python tests are also discoverable in the Testing sidebar
  (`python.testing.unittestEnabled` is set in `.vscode/settings.json`).
- `.vscode/launch.json` can debug the current Python test file or the whole
  backend suite.

### IntelliJ IDEA

Shared run configurations live in `.run/` and appear in the Run dropdown
(folder **end4-pC**):

- **Test: all** — `tests/run-all.sh`
- Test: Python / QML + hosted / hosted shell only / QML compile / functional coverage
- **Run: shell from checkout** — `scripts/run-shell-checkout.sh`
  (stop the live shell first; see the script header)

## Red gates

`run-all.sh` is a report, not a rubber stamp: a non-zero exit is expected while
the tree has failing or uncovered areas. The per-gate output names the failing
gate and file. On this checkout the first full run showed:

- **Python** 626 tests, 1 error + 1 failure:
  - `test_session_restore_wiring.SessionRestoreWiringTests.test_busy_checkbox_write_defers_a_real_prepare_exit`
    (`const exitCallback` no longer found in `services/SessionRestore.qml`)
  - `test_all_no_commands_wiring.AllCapsTests.test_all_has_no_commands`
    (`commands: 0` no longer in `services/LauncherSearch.qml`; the caps now
    reserve command slots for Settings results)
- **QML hosted** 89/95 files pass; one assertion failed in each of
  `tst_settings_search.qml`, `tst_default_apps_rows.qml`,
  `tst_categories_settings.qml`, `tst_unified_settings.qml`,
  `tst_keybind_capture.qml`, `tst_compositor_detect.qml`
- **QML compile** passes.
- **Functional coverage** 52 unmapped areas plus four test files missing from
  `tests/shell-tests/shell.qml`'s list (`tst_moewalls`,
  `tst_ReorderableColumn`, `tst_settings_new_panes`,
  `tst_sidebar_scroll_lock`).

The older docs/plans baseline (`tst_bar_content`, `tst_thumbnail_image`,
unresolved-type diagnostics) no longer matches this tree. Compare against the
latest run, not the prose.
