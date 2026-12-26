# Battery Usage Timeline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show clock hours under Battery usage and reveal time and charge along the curve on hover.

**Architecture:** Share one timestamp-to-pixel mapping between the existing Canvas, the bottom axis and the pointer. Use native QML items for the moving overlay so pointer movement need not repaint the curve.

**Tech Stack:** Quickshell, Qt Quick, Qt Test.

**Spec:** [Battery usage timeline](../specs/2026-12-26-battery-timeline-design.md)

## Global Constraints

Keep the existing 180-reading window, curve styling, theme colors and usage cards. No change to battery collection, storage, settings or other graphs.

## Review Focus

1. Uneven timestamps must not distort hour positions.
2. The pointer must stay on the curve between samples and at both ends.
3. Leaving the plot must hide only the moving overlay.
4. Short histories and narrow widths should retain readable labels.
5. Resetting history must not leave a stale guide or divide by zero.

---

### Task 1: Add and test the timeline on the Battery settings page

**Files:** `modules/ii/settings/pages/BatteryConfig.qml:42-56,200-277`, `tests/shell-tests/tst_battery_settings_page.qml`.

**Interfaces:** Keep `page.usageChartItem` and `page.chartPoints` (`{t: milliseconds, p: fraction}[]`). Share `xForTime(t: real): real` and `yForCharge(p: real): real` between the curve and markers.

- [x] **Test first.** Use a local-time fixture at 12:00, 12:30 and 14:00 with charges 50%, 80% and 50%, restoring `Battery.history` in cleanup. For `BATTERY_GRAPH_UI_TEST=1`, host the page in a shown `Window`, force only its usage section visible, and use `mouseMove` on the rendered chart.

```js
// test_hour_positions: 12:30 is one quarter of the way across, not halfway.
fuzzyCompare(chart.xForTime(noon + 1800000), left + plotWidth / 4, 0.5)
compare(axis.tickTimes, [noon, noon + 3600000, noon + 7200000])
// test_pointer: moving to the middle should show 13:00 and 70%.
compare(readout.text, Qt.formatTime(new Date(noon + 3600000), format) + " · 70%")
fuzzyCompare(dot.y + dot.height / 2, chart.yForCharge(0.7), 0.5)
// Repeat at each end.
verify(readout.x >= 0 && readout.x + readout.width <= chart.width)
// test_leave: move outside the plot.
verify(!guide.visible && !dot.visible && !readout.visible && axis.visible)
// test_short_history: show the two endpoints at 320px without overlap.
verify(first.x + first.width <= last.x)
// test_history_reset: replace the points with one or no readings.
verify(!axis.visible && !guide.visible && !readout.visible)
```

- [x] **Run from `end4-pC`** and confirm the new test fails because the axis and hover state are absent.

```bash
(
  d=$(mktemp -d /tmp/opencode/battery.XXXXXX) || exit 1
  trap 'rm -rf -- "$d"' EXIT
  env -i PATH=/usr/bin:/bin LANG=C.UTF-8 HOME="$d" TMPDIR="$d" XDG_RUNTIME_DIR="$d" \
    DBUS_SYSTEM_BUS_ADDRESS="unix:path=$d/no-system-bus" WLR_BACKENDS=headless \
    WLR_RENDERER=pixman QT_QUICK_BACKEND=software BATTERY_GRAPH_UI_TEST=1 \
    QUICKSHELL_TEST_FILES=tst_battery_settings_page.qml SHELL_TEST_TIMEOUT_SECONDS=25 \
    dbus-run-session -- cage -- bash tests/run-shell-tests.sh
)
```

- [x] **Draw the axis.** Use the actual first and last times and the existing padded charge range. Add the baseline and hour ticks, falling back to endpoints for short spans. Use `StringUtils.removeSecondsFromFormat(DateTime.timeFormat)` and thin crowded ticks.
- [x] **Add the hover overlay.** Use `HoverHandler.point.position.x` to interpolate along the segment under the mouse. Position the guide, dot and `StyledToolTipContent` together. Keep the tooltip inside the plot and leave scrolling to `ContentPage`.
- [x] **Repeat the command.** Require the new cases to run with no failures or skips and `SHELL_TEST_RESULT passed=1 failed=0 skipped=0 total=1`.
- [x] **Review.** Check the first and last pixels and the midpoint at 320 and 860 px in 12/24-hour formats. Verify the dot, tooltip and axis align, the surrounding page still scrolls, and the cards stay clear. Run `git diff --check` and inspect the scoped diff. Leave changes uncommitted unless requested.
