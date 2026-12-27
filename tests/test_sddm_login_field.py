#!/usr/bin/env python3
"""Static contract tests for the greeter login field and user dropdown.

The ii password field, its Password/PIN toggle and the circular login
(arrow) button must live in one pill block. The toggle cycles
password <-> PIN: PIN mode filters to digits, requests the numeric
keyboard hint and shows the PIN placeholder. The user dropdown button
must toggle its popup closed on a second click -- with
CloseOnPressOutside the press closed the popup and the click handler
reopened it, so the dropdown could never be closed from its button.
"""

import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
THEME = ROOT / "sddm/ii-sddm-theme/Components"
II_LOGIN = THEME / "InputLogin.qml"
WAFFLE_FIELD = THEME / "Waffle/PasswordField.qml"
REVEAL = THEME / "Waffle/RevealButton.qml"
USER_BUTTON = THEME / "UserButton.qml"


class IiLoginFieldTests(unittest.TestCase):
    def setUp(self):
        self.text = II_LOGIN.read_text()

    def test_single_block_no_separate_login_pill(self):
        # The old separate login-button wrapper pill is gone; the
        # button is anchored inside the password block itself.
        self.assertNotIn("id: login\n", self.text)
        self.assertIn("id: passwordBackground", self.text)
        button = re.search(r"id: loginButton[\s\S]{0,400}?anchors \{([\s\S]*?)\}", self.text)
        self.assertIsNotNone(button)
        self.assertIn("right: parent.right", button.group(1))
        self.assertIn("rightMargin: 8", button.group(1))

    def test_no_inner_inset_pill(self):
        self.assertNotIn("Colors.surface_container_low\n                radius: Appearance.rounding.full\n                \n                // overkill", self.text)
        self.assertIn('id: fieldBackground', self.text)
        self.assertIn('color: "transparent"', self.text.split("id: fieldBackground")[1][:200])

    def test_cyclic_password_pin_toggle(self):
        self.assertIn("property bool pinMode: false", self.text)
        self.assertIn("id: modeToggle", self.text)
        self.assertIn('loginContainer.pinMode ? "password" : "pin"', self.text)
        toggle = re.search(r"id: modeToggle[\s\S]{0,800}?onClicked: \{([^}]*)\}", self.text)
        self.assertIsNotNone(toggle)
        self.assertIn("pinMode = !loginContainer.pinMode", toggle.group(1))
        self.assertIn('password.text = ""', toggle.group(1))

    def test_pin_mode_is_digits_only(self):
        self.assertIn("Qt.ImhDigitsOnly", self.text)
        self.assertIn(r'text.replace(/\D/g, "")', self.text)
        self.assertIn('"Enter PIN"', self.text)
        self.assertIn('"Incorrect PIN"', self.text)

    def test_password_and_pin_use_the_material_shape_figures(self):
        # Both modes render the MaterialShape figures (PasswordChars),
        # not plain dots: shapedInput must not exclude PIN mode.
        self.assertIn("readonly property bool shapedInput: usePasswordChars", self.text)
        self.assertNotIn("usePasswordChars && !pinMode", self.text)
        self.assertIn("usePasswordChars: loginContainer.shapedInput", self.text)
        self.assertIn("passwordModel: passwordCharsModel", self.text)


class WaffleLoginFieldTests(unittest.TestCase):
    def setUp(self):
        self.text = WAFFLE_FIELD.read_text()

    def test_cyclic_password_pin_toggle(self):
        self.assertIn("property bool pinMode: false", self.text)
        self.assertIn("id: modeToggle", self.text)
        # Fluent pin_24_regular / password_24_regular glyphs.
        self.assertIn("\\uf602", self.text)
        self.assertIn("\\uf59e", self.text)
        self.assertIn("Qt.ImhDigitsOnly", self.text)
        self.assertIn(r'text.replace(/\D/g, "")', self.text)

    def test_no_dangling_pin_field_references(self):
        self.assertNotIn("passwordFieldPin", REVEAL.read_text())
        self.assertNotIn("passwordFieldPin", self.text)


class UserDropdownToggleTests(unittest.TestCase):
    def setUp(self):
        self.text = USER_BUTTON.read_text()

    def test_button_toggles_popup(self):
        self.assertIn("if (userPopup.opened)", self.text)
        self.assertIn("userPopup.close()", self.text)
        self.assertIn("userPopup.open()", self.text)

    def test_close_policy_does_not_reopen_on_button_press(self):
        # Plain CloseOnPressOutside (not the Parent variant) breaks the
        # toggle: press closes, click handler reopens. Check the actual
        # closePolicy line, not comments explaining the bug.
        line = re.search(r"closePolicy: ([^\n]+)", self.text)
        self.assertIsNotNone(line)
        self.assertIn("CloseOnPressOutsideParent", line.group(1))
        self.assertIsNone(re.search(r"CloseOnPressOutside(?!Parent)", line.group(1)))

    def test_arrow_keys_navigate_open_popup(self):
        self.assertIn("Qt.Key_Up", self.text)
        self.assertIn("Qt.Key_Down", self.text)
        self.assertIn("userList.currentIndex = Math.max(0", self.text)
        self.assertIn("userList.currentIndex = Math.min(userIsland.userCount", self.text)

    def test_popup_highlight_syncs_on_open(self):
        self.assertIn("onOpened: userList.currentIndex = userIsland.currentIndex", self.text)


if __name__ == "__main__":
    unittest.main()
