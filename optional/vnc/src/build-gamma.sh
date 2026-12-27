#!/usr/bin/env bash
# Build the tiny wlr-gamma-control helper used to black out a monitor without
# affecting what WayVNC captures.
set -euo pipefail
src_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out="${1:?output path required}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
wayland-scanner client-header "$src_dir/wlr-gamma-control-unstable-v1.xml" "$tmp/gamma-client-protocol.h"
wayland-scanner private-code "$src_dir/wlr-gamma-control-unstable-v1.xml" "$tmp/gamma-protocol.c"
# The C source includes "gamma-client-protocol.h".
gcc -O2 -I"$tmp" -o "$out" "$src_dir/end4pc-vnc-gamma.c" "$tmp/gamma-protocol.c" $(pkg-config --cflags --libs wayland-client)
