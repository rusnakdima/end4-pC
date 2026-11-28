#!/usr/bin/env python3
"""Offline tests for scripts/brightness/backlight_devices.py.

Verifies the sysfs -> DRM connector -> backlight device mapping without
touching real hardware.
"""

import importlib.machinery
import importlib.util
import os
import tempfile
import unittest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HELPER = os.path.join(REPO, "scripts", "brightness", "backlight_devices.py")

loader = importlib.machinery.SourceFileLoader("backlight_devices", HELPER)
spec = importlib.util.spec_from_loader("backlight_devices", loader)
devices = importlib.util.module_from_spec(spec)
loader.exec_module(devices)


class BacklightDeviceDiscoveryTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.join(self.tmp.name, "backlight")
        os.mkdir(self.root)
        self.targets = os.path.join(self.tmp.name, "drm")
        os.mkdir(self.targets)

    def tearDown(self):
        self.tmp.cleanup()

    def add_device(self, name, connector):
        dev = os.path.join(self.root, name)
        os.mkdir(dev)
        target = os.path.join(self.targets, connector)
        os.mkdir(target)
        os.symlink(target, os.path.join(dev, "device"))
        return dev

    def test_maps_connector_to_backlight_device(self):
        self.add_device("amdgpu_bl1", "card1-eDP-1")
        self.add_device("intel_backlight", "card0-LVDS-1")
        self.assertEqual(devices.discover(self.root), {
            "eDP-1": "amdgpu_bl1",
            "LVDS-1": "intel_backlight",
        })

    def test_strips_card_prefix_only_once(self):
        self.add_device("nv_backlight", "card0-DP-2")
        self.assertEqual(devices.discover(self.root), {"DP-2": "nv_backlight"})

    def test_skips_entries_without_device_symlink(self):
        self.add_device("amdgpu_bl1", "card1-eDP-1")
        os.mkdir(os.path.join(self.root, "keyboard-backlight"))
        self.assertEqual(devices.discover(self.root), {"eDP-1": "amdgpu_bl1"})

    def test_format_mapping_is_sorted_lines(self):
        self.add_device("intel_backlight", "card0-LVDS-1")
        self.add_device("amdgpu_bl1", "card1-eDP-1")
        self.assertEqual(devices.format_mapping(devices.discover(self.root)),
                         "LVDS-1 intel_backlight\neDP-1 amdgpu_bl1\n")


if __name__ == "__main__":
    unittest.main()
