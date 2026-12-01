#!/usr/bin/env python3
"""Watch a Bluetooth AVRCP headset button and turn a long press into the
end4-pC voice assistant, while a short press keeps acting as play/pause.

The headset here (sp16) emits KEY_PLAYCD/KEY_PAUSECD for its multi-function
button. A short tap should still control media, but holding it should start
the voice assistant (listening + floating chat) instead of being swallowed.

Run as a user service:
    systemctl --user enable --now end4pc-headset-voice.service
"""

import os
import re
import subprocess
import sys
import time

THRESHOLD = 0.4  # seconds held before it counts as a voice-assistant trigger
TARGET_CODES = {200, 201}  # KEY_PLAYCD, KEY_PAUSECD


def find_device():
    base = "/sys/class/input"
    try:
        entries = os.listdir(base)
    except OSError:
        return None
    for entry in entries:
        if not entry.startswith("event"):
            continue
        name_path = os.path.join(base, entry, "device", "name")
        try:
            with open(name_path, encoding="utf-8") as handle:
                name = handle.read().strip()
        except OSError:
            continue
        if "AVRCP" in name or "sp16" in name.lower():
            return os.path.join("/dev/input", entry)
    return None


def qs_config_path():
    env = os.environ.get("end4pc_qs_config_path")
    if env:
        return env
    return os.path.expanduser("~/.config/quickshell/end4-pC")


def trigger_assistant():
    try:
        subprocess.run(
            ["qs", "-p", qs_config_path(), "ipc", "call", "voiceAssistant", "toggle"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except Exception as exc:  # noqa: BLE001
        print(f"headset-voice: assistant trigger failed: {exc}", file=sys.stderr, flush=True)


def short_press_media():
    try:
        subprocess.run(
            ["playerctl", "play-pause"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except Exception as exc:  # noqa: BLE001
        print(f"headset-voice: playerctl failed: {exc}", file=sys.stderr, flush=True)


def monitor(dev):
    print(f"headset-voice: monitoring {dev}", file=sys.stderr, flush=True)
    press_times = {}
    try:
        proc = subprocess.Popen(
            ["stdbuf", "-oL", "evtest", dev],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
        )
    except FileNotFoundError:
        print("headset-voice: evtest not found", file=sys.stderr, flush=True)
        return

    for line in proc.stdout:
        match = re.search(r"code\s+(\d+).*value\s+([01])", line)
        if not match:
            continue
        code = int(match.group(1))
        value = int(match.group(2))
        if code not in TARGET_CODES:
            continue
        if value == 1:
            # Ignore auto-repeat presses; keep the original press time.
            if code not in press_times:
                press_times[code] = time.monotonic()
                print(f"headset-voice: press code={code}", file=sys.stderr, flush=True)
        else:
            start = press_times.pop(code, None)
            if start is None:
                continue
            duration = time.monotonic() - start
            print(f"headset-voice: release code={code} held={duration:.2f}s", file=sys.stderr, flush=True)
            if duration >= THRESHOLD:
                trigger_assistant()
            else:
                short_press_media()
    proc.wait()


def main():
    while True:
        dev = find_device()
        if not dev:
            time.sleep(5)
            continue
        monitor(dev)
        # Device disappeared or evtest exited: wait and rescan.
        time.sleep(2)


if __name__ == "__main__":
    main()
EOF
chmod +x /mnt/Other/THEMES/end4-pC/scripts/headset-voice-button.py