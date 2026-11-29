import qs.modules.common.widgets
import qs.modules.common
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

RippleButton {
    id: root
    signal userToggled(bool value)
    property string buttonIcon
    property alias iconSize: iconWidget.iconSize
    colBackgroundHover: "transparent"

    Layout.fillWidth: true
    Layout.leftMargin: 8
    Layout.rightMargin: 8
    Layout.bottomMargin: 6 //Visually it works and I don't know why this should be handled by the parent.
    implicitHeight: contentItem.implicitHeight + 8 
    font.pixelSize: Appearance.font.pixelSize.small
    
    // Let the button toggle `checked` through its own checkable handling so
    // an external `checked: Config.options.x` binding is no longer overwritten
    // by an imperative assignment here.
    checkable: true
    onClicked: root.userToggled(root.checked)

    contentItem: RowLayout {
        spacing: 10
        OptionalMaterialSymbol {
            id: iconWidget
            icon: root.buttonIcon
            opacity: root.enabled ? 1 : 0.4
            iconSize: Appearance.font.pixelSize.larger
        }
        StyledText {
            id: labelWidget
            Layout.fillWidth: true
            text: root.text
            elide: Text.ElideRight
            font: root.font
            color: Appearance.colors.colOnSecondaryContainer
            opacity: root.enabled ? 1 : 0.4
        }
        StyledSwitch {
            id: switchWidget
            down: root.down
            Layout.fillWidth: false
            checked: root.checked
            // Route through click() so the same checkable toggle runs as for
            // a click on the button body.
            onClicked: root.click()
        }
    }
}

