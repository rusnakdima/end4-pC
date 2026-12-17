#!/usr/bin/env bash
#
# Pixel-level check of the native annotation editor.
#
# Needs a running end4-pC session with this build loaded; skips (exit 0) when
# the shell's screenshotEditor IPC is not reachable, so it is safe in CI.
#
# It opens a white fixture, injects one known pen stroke, exports the canvas
# and checks the pixels: the export must be the fixture's size and the stroke
# must be where and what it was drawn. Then it exports the plain image again
# to prove an empty canvas still produces the untouched screenshot.
#
set -euo pipefail

# `qs ipc call` exits 0 even when the target is missing (it prints
# "Target not found."), so the probe checks the output, not the status.
probe=$(qs -c end4-pC ipc call screenshotEditor close 2>&1 || true)
case "$probe" in
    *"Target not found"*|*"not running"*|*"Could not connect"*)
        echo "SKIP: end4-pC shell is not running this build ($probe)"
        exit 0
        ;;
esac

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

wait_for_file() {
    for _ in $(seq 1 30); do
        [[ -s "$1" ]] && return 0
        sleep 0.1
    done
    echo "FAIL: $1 was never written"
    exit 1
}

pixel_at() {
    magick "$1" -crop 1x1+"$2"+"$3" -format '%[fx:int(255*r)],%[fx:int(255*g)],%[fx:int(255*b)]' info:
}

magick -size 200x120 xc:white "$work/fixture.png"

qs -c end4-pC ipc call screenshotEditor openPath "$work/fixture.png"
sleep 0.3
qs -c end4-pC ipc call screenshotEditor addStroke \
  '{"tool":"pen","color":"#ff0000","width":8,"points":[{"x":10,"y":10},{"x":190,"y":10}]}'
qs -c end4-pC ipc call screenshotEditor exportTo "$work/out.png"
wait_for_file "$work/out.png"

size=$(magick identify -format '%wx%h' "$work/out.png")
[[ "$size" == "200x120" ]] || { echo "FAIL: exported size $size, expected 200x120"; exit 1; }

pixel=$(pixel_at "$work/out.png" 100 10)
[[ "$pixel" == "255,0,0" ]] || { echo "FAIL: stroke pixel $pixel, expected 255,0,0"; exit 1; }

# An empty canvas must still export the plain screenshot.
qs -c end4-pC ipc call screenshotEditor close
qs -c end4-pC ipc call screenshotEditor openPath "$work/fixture.png"
sleep 0.3
qs -c end4-pC ipc call screenshotEditor exportTo "$work/plain.png"
wait_for_file "$work/plain.png"

pixel=$(pixel_at "$work/plain.png" 100 10)
[[ "$pixel" == "255,255,255" ]] || { echo "FAIL: plain pixel $pixel, expected 255,255,255"; exit 1; }

qs -c end4-pC ipc call screenshotEditor close
echo "PASS: render check"
