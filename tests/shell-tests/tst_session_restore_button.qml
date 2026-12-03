import QtQuick
import QtTest
import qs
import qs.modules.common
import qs.modules.ii.bar as Bar

/**
 * The session-restore util button must have the same hover size as the other
 * UtilButtons in its Flow. It used to be pinned to 26 px while every sibling
 * expanded to 54 px, which made the row feel inconsistent under the cursor.
 */
TestCase {
    id: testCase
    name: "SessionRestoreButton"
    when: true

    property int originalCornerStyle: 0
    property var host: null
    property var button: null

    Component {
        id: hostFactory
        Item {
            width: 400
            height: 40
        }
    }

    Component {
        id: buttonFactory
        Bar.SessionRestoreButton {}
    }

    Component {
        id: menuFactory
        Bar.SessionRestoreMenu {}
    }

    function init() {
        testCase.originalCornerStyle = Config.options.bar.cornerStyle
        Config.options.bar.cornerStyle = 3 // Material: the UtilButton path
        testCase.host = hostFactory.createObject(null)
        testCase.button = buttonFactory.createObject(testCase.host)
        verify(testCase.button !== null)
        tryVerify(() => testCase.button.activeButton !== null, 2000,
                  "the material UtilButton was not created")
    }

    function cleanup() {
        if (testCase.button !== null) {
            testCase.button.destroy()
            testCase.button = null
        }
        if (testCase.host !== null) {
            testCase.host.destroy()
            testCase.host = null
        }
        Config.options.bar.cornerStyle = testCase.originalCornerStyle
    }

    function test_material_button_expands_and_collapses_with_its_util_button() {
        compare(testCase.button.activeButton.implicitWidth, 26)
        compare(testCase.button.implicitWidth, 26)

        testCase.button.activeButton.forceHovered = true
        tryVerify(() => testCase.button.activeButton.implicitWidth === 54, 2000,
                  "the UtilButton did not expand on hover")
        tryVerify(() => testCase.button.implicitWidth === 54, 2000,
                  "the SessionRestoreButton wrapper did not follow the UtilButton")

        testCase.button.activeButton.forceHovered = false
        tryVerify(() => testCase.button.implicitWidth === 26, 2000,
                  "the SessionRestoreButton wrapper did not collapse again")
    }

    function test_the_menu_component_compiles() {
        compare(menuFactory.status, Component.Ready, menuFactory.errorString())
    }
}
