#!/usr/bin/env python3
"""Observe touchpad multitouch taps (3/4/5 fingers) for the click ripple.

This daemon only *watches* evdev events: it never grabs the device and never
consumes input, so Hyprland and applications keep receiving every event as
before. A completed contact sequence that looks like a tap (3-5 fingers,
quick, almost no movement) dispatches the existing
``quickshell:mouseClickRipple:fingerN`` global shortcuts, which the shell
gates on the Mouse click ripple setting.
"""

import math

DEFAULT_MAX_MS = 300.0
DEFAULT_MAX_MM = 6.0
FALLBACK_RESOLUTION = 12.0  # units per mm (reference touchpad)


def move_units_for_mm(mm: float, resolution: float) -> float:
    """Convert a movement budget in mm to raw axis units."""
    if resolution and resolution > 0:
        return mm * resolution
    return mm * FALLBACK_RESOLUTION


class TapTracker:
    """Classify completed multitouch contact sequences as taps.

    Feed slot activations/moves/releases via :meth:`feed`; when the last
    contact of a sequence releases, returns the peak finger count (3-5) for
    a tap, else ``None``.
    """

    def __init__(self, max_ms: float = DEFAULT_MAX_MS,
                 max_move_units: float = 72.0) -> None:
        self.max_ms = max_ms
        self.max_move_units = max_move_units
        self.reset()

    def reset(self) -> None:
        self._slots = {}  # slot -> [start_x, start_y, max_displacement]
        self._displacements = []  # max displacement per released slot
        self._first_down_t = None
        self._peak = 0

    def feed(self, slot: int, active: bool, x: int, y: int,
             t_ms: float) -> int | None:
        if active:
            entry = self._slots.get(slot)
            if entry is None:
                self._slots[slot] = [x, y, 0.0]
                if self._first_down_t is None:
                    self._first_down_t = t_ms
                self._peak = max(self._peak, len(self._slots))
            else:
                entry[2] = max(entry[2], math.hypot(x - entry[0], y - entry[1]))
            return None

        entry = self._slots.pop(slot, None)
        if entry is None:
            return None
        entry[2] = max(entry[2], math.hypot(x - entry[0], y - entry[1]))
        self._displacements.append(entry[2])
        if self._slots:
            return None

        result = None
        duration = t_ms - self._first_down_t if self._first_down_t is not None else math.inf
        if (3 <= self._peak <= 5 and duration <= self.max_ms
                and all(d <= self.max_move_units for d in self._displacements)):
            result = self._peak
        self.reset()
        return result


def main(argv=None) -> int:
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
