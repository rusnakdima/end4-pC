import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets

/*
 * The live editor shown beside a settings search hit. Shared by the launcher
 * and the in-Settings search pane so both surfaces expose exactly the same
 * controls and the same "6+ options stay collapsed" rule.
 */
Item {
    id: root

    property var control: null
    readonly property bool hasControl: control !== null
        && (control.type !== "select" || control.options.length < 5)

    implicitWidth: loader.item?.implicitWidth ?? ((control?.type === "slider" || control?.type === "text") ? 180 : 0)
    implicitHeight: loader.item?.implicitHeight ?? 0
    Layout.alignment: Qt.AlignVCenter
    Layout.preferredWidth: (control?.type === "slider" || control?.type === "text") ? 180 : implicitWidth

    Loader {
        id: loader
        active: root.hasControl
        visible: active
        anchors.centerIn: parent
        sourceComponent: switch (root.control?.type) {
            case "switch": return switchControl
            case "spin": return spinControl
            case "select": return selectControl
            case "slider": return sliderControl
            case "text": return textControl
            default: return null
        }
    }

    Component {
        id: switchControl
        StyledSwitch {
            id: toggleSwitch
            onClicked: root.control.set(checked)
            Binding {
                target: toggleSwitch
                property: "checked"
                value: root.control.get()
            }
        }
    }

    Component {
        id: spinControl
        StyledSpinBox {
            id: spinBox
            from: root.control.from
            to: root.control.to
            stepSize: root.control.stepSize
            onValueChanged: {
                if (value !== root.control.get()) root.control.set(value)
            }
            Binding {
                target: spinBox
                property: "value"
                value: root.control.get()
            }
        }
    }

    Component {
        id: sliderControl
        ConfigSlider {
            id: sliderWidget
            showLabel: false
            from: root.control.from
            to: root.control.to
            stopIndicatorValues: root.control.stopIndicatorValues
            usePercentTooltip: root.control.usePercentTooltip
            onMoved: root.control.set(value)
            Binding {
                target: sliderWidget
                property: "value"
                value: root.control.get()
            }
        }
    }

    Component {
        id: textControl
        MaterialTextField {
            id: textField
            objectName: "inlineText"
            implicitWidth: 180
            implicitHeight: 34
            topPadding: 4
            bottomPadding: 4
            placeholderText: root.control.placeholder ?? ""
            onEditingFinished: root.control.set(text)
            Binding {
                target: textField
                property: "text"
                value: String(root.control.get() ?? "")
            }
        }
    }

    Component {
        id: selectControl
        ConfigSelectionArray {
            options: root.control.options
            textOnlyWhenActive: root.control.options.every(option => option.icon)
                && (root.control.options.length > 2
                    || root.control.options.reduce((total, option) => total + option.displayName.length, 0) > 16)
            currentValue: root.control.get()
            onSelected: newValue => root.control.set(newValue)
        }
    }
}
