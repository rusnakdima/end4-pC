#!/usr/bin/env python3
"""Static contract tests for the SDDM greeter login-readiness gate.

A fast login (click/Enter straight after the greeter appears, e.g. via
lock-screen fast user switching back to the same user) can call sddm.login()
before the greeter<->daemon Connect handshake finished; SDDM then never
receives the Login message and no journal line is written. The greeter must
gate submission on the `connected` signal (with a timer fallback) and must
not stay stuck in "logging in" when SDDM never answers.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
II_LOGIN = ROOT / "sddm/ii-sddm-theme/Components/InputLogin.qml"
WAFFLE_LOGIN = ROOT / "sddm/ii-sddm-theme/Components/WaffleLoginInterface.qml"


class InputLoginGateTests(unittest.TestCase):
    def setUp(self):
        self.text = II_LOGIN.read_text()

    def test_login_fires_only_through_the_readiness_gate(self):
        # One call site, inside attemptLogin(), which refuses to submit
        # before the greeter is connected.
        self.assertEqual(self.text.count("sddm.login(effectiveUsername"), 1)
        self.assertIn("function attemptLogin()", self.text)
        gate = re.search(r"function attemptLogin\(\) \{([^}]*)\}", self.text)
        self.assertIsNotNone(gate)
        self.assertIn("loginReady", gate.group(1))
        self.assertIn("sddm.login(effectiveUsername", gate.group(1))

    def test_connected_signal_and_fallback_timer_open_the_gate(self):
        self.assertIn("function onConnected()", self.text)
        self.assertIn("loginReady = true", self.text)
        self.assertIn("readyFallbackTimer", self.text)

    def test_login_button_disabled_until_ready(self):
        match = re.search(r'id: loginButton[\s\S]{0,600}?enabled: ([^\n]+)', self.text)
        self.assertIsNotNone(match)
        self.assertIn("loginReady", match.group(1))

    def test_stuck_login_times_out_back_to_editable(self):
        self.assertIn("loginTimeoutTimer", self.text)
        timer = re.search(r'id: loginTimeoutTimer[\s\S]{0,300}?onTriggered: \{([^}]*)\}', self.text)
        self.assertIsNotNone(timer)
        self.assertIn("isLoggingIn = false", timer.group(1))


class WaffleLoginGateTests(unittest.TestCase):
    def setUp(self):
        self.text = WAFFLE_LOGIN.read_text()

    def test_waffle_login_gated_on_connected(self):
        self.assertIn("loginReady", self.text)
        self.assertIn("function onConnected()", self.text)
        # Both submission paths (Enter key and PasswordField request) gate.
        self.assertGreaterEqual(self.text.count("if (!waffle.loginReady)"), 2)

    def test_waffle_stuck_login_times_out(self):
        self.assertIn("loginTimeoutTimer", self.text)
        self.assertIn("resetLoginUi", self.text)


if __name__ == "__main__":
    unittest.main()
