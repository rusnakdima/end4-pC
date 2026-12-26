# Battery usage timeline

The Battery settings graph should answer “when did the charge change?” both at a glance and at the pointer.

## Interaction

- Keep a thin horizontal line below the curve, above the summary cards. Mark local clock hours with short ticks and labels such as `13:00`, `14:00`, `15:00`. Use the shell's 12/24-hour preference without seconds.
- While the pointer moves across the plot, show a vertical guide to the baseline, a dot on the curve and a compact readout such as `14:35 · 72%`. Keep it inside the chart at either edge. On exit hide just the guide, dot and readout.
- For history shorter than an hour, show the start and end times. Avoid overlapping labels when space is tight. Keep the collecting-data state until there are two readings.

## Approaches

Hover alone keeps the chart sparse but hides the time scale. The user chose both a permanent hour axis and hover details. Use the recorded timestamps for horizontal positions instead of assuming equally spaced readings, so pauses do not shift clock labels away from the data. Track the drawn line between readings; the readout describes the curve, not additional measurements.

## Scope

Keep the existing 180-reading window, curve styling, theme colors and usage cards. Use native Quickshell QML. No change to battery collection, storage, settings or other graphs.
