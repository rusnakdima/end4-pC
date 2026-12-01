#!/usr/bin/env bash
# Report which layer controls Bluetooth output volume.
#
# `softVolumes: [1.0, 1.0]` means PipeWire is NOT attenuating in software; the
# headset's AVRCP hardware volume decides loudness. With the end4-pC WirePlumber
# fragment active, the node's softVolumes should track the actual volume.
set -uo pipefail

echo "default sink: $(pactl get-default-sink 2>/dev/null)"
echo "pactl: $(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | head -1)"
echo "wpctl: $(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)"

pw-dump 2>/dev/null | python3 -c '
import json, sys
data = json.load(sys.stdin)
for obj in data:
    info = obj.get("info", {})
    props = info.get("props", {})
    name = str(props.get("node.name", ""))
    if obj.get("type") == "PipeWire:Interface:Node" and name.startswith("bluez_output."):
        print("node:", name)
        print("  api.bluez5.profile:", props.get("api.bluez5.profile", "?"))
        print("  bluez5.hw-volume:", props.get("bluez5.hw-volume", "<default>"))
        params = info.get("params", {})
        node_props = (params.get("Props") or [{}])[0]
        print("  channelVolumes:", node_props.get("channelVolumes"))
        print("  softVolumes:", node_props.get("softVolumes"))
    if obj.get("type") == "PipeWire:Interface:Device" and str(props.get("device.name", "")).startswith("bluez_card."):
        print("device:", props.get("device.name"))
        print("  bluez5.hw-volume:", props.get("bluez5.hw-volume", "<default>"))
        if props.get("bluez5.enable-hw-volume") is not None:
            print("  bluez5.enable-hw-volume:", props.get("bluez5.enable-hw-volume"))
        for route in (info.get("params", {}).get("Route") or []):
            if route.get("direction") == "Output":
                rp = route.get("props", {})
                print("  route", route.get("name"), "channelVolumes:", rp.get("channelVolumes"),
                      "volumeStep:", rp.get("volumeStep"))
'
