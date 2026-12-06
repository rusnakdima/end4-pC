#!/usr/bin/env python3
"""Add Alt + 3/4/5-finger gesture hooks for the click ripple.

end4-pC owns the managed block below. Alt-modified gestures are used so the
user's existing plain 3-finger move/pinch and 4-finger workspace gestures keep
working. Plain 5-finger swipe is free, so it gets a hook too.

The hook is wrapped in pcall: a failed dispatch must never take down the
compositor's gesture callback.
"""

import argparse
from pathlib import Path

START = "-- >>> end4-pC click gesture hooks"
END = "-- <<< end4-pC click gesture hooks"

MANAGED_BLOCK = "\n".join((
    START,
    "local function end4pcClickRipple(fingers)",
    "    local ok, err = pcall(function()",
    '        hl.dsp.global("quickshell:mouseClickRipple:finger" .. fingers)',
    "    end)",
    "    if not ok then",
    '        hl.notification.create({ text = "Mouse click ripple gesture failed: "'
    ' .. tostring(err), timeout = 3000 })',
    "    end",
    "end",
    'hl.gesture({ fingers = 3, direction = "swipe", mods = "ALT",'
    " action = function() end4pcClickRipple(3) end })",
    'hl.gesture({ fingers = 4, direction = "swipe", mods = "ALT",'
    " action = function() end4pcClickRipple(4) end })",
    'hl.gesture({ fingers = 5, direction = "swipe", mods = "ALT",'
    " action = function() end4pcClickRipple(5) end })",
    'hl.gesture({ fingers = 5, direction = "swipe",'
    " action = function() end4pcClickRipple(5) end })",
    END,
    "",
))


def has_managed_block(text: str) -> bool:
    return START in text and END in text and "end4pcClickRipple" in text


def patch(text: str) -> tuple[str, int]:
    if has_managed_block(text):
        return text, 0
    source_text = text
    if START in source_text and END in source_text:
        before = source_text[:source_text.index(START)]
        after = source_text[source_text.index(END) + len(END):]
        source_text = before + after.lstrip("\n")
    result = source_text
    if result and not result.endswith("\n"):
        result += "\n"
    if result.strip():
        result += "\n"
    return result + MANAGED_BLOCK, 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", required=True, type=Path, help="hyprland.lua to patch")
    args = parser.parse_args()
    original = args.file.read_text()
    patched, count = patch(original)
    if count:
        args.file.write_text(patched)
        print("[session-restore] added Alt + 3/4/5-finger click ripple hooks")
    else:
        print("[session-restore] click gesture hooks already configured")


if __name__ == "__main__":
    main()
