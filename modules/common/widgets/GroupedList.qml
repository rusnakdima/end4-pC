import qs.modules.common
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    default property list<Item> items
    property real bigRadius: Appearance.rounding.normal
    property real smallRadius: Appearance.rounding.unsharpenmore
    property color bgcolor: Appearance.colors.colSurfaceCard
    property real itemVerticalPadding: 24
    property bool glass: false
    Layout.fillWidth: true
    implicitHeight: col.implicitHeight

    // A child that hides itself leaves no row behind: the row collapses to
    // zero height and stops painting, so a hidden control no longer leaves an
    // empty band. The row itself is deliberately never hidden: Item.visible
    // is inherited, so hiding the row would hide the child too, and the row
    // could then never come back when the child becomes visible again.
    readonly property int firstShownIndex: {
        for (let i = 0; i < items.length; i++)
            if (items[i] && items[i].visible !== false) return i;
        return -1;
    }
    readonly property int lastShownIndex: {
        for (let i = items.length - 1; i >= 0; i--)
            if (items[i] && items[i].visible !== false) return i;
        return -1;
    }

    // A Repeater has no useful implicitHeight of its own: its delegates are
    // injected into contentArea, so summing them is the only way to reserve
    // the row's height. Without this, every repeated control collapses into
    // `itemVerticalPadding` and the delegates paint over the next row.
    function rowImplicitHeight(child) {
        if (!child) return 0;
        if (child.implicitHeight > 0) return child.implicitHeight;
        if (typeof child.count === "number" && typeof child.itemAt === "function") {
            let total = 0;
            for (let i = 0; i < child.count; i++) {
                const delegate = child.itemAt(i);
                if (delegate && delegate.visible !== false) total += delegate.implicitHeight;
            }
            return total;
        }
        return 0;
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        spacing: 2

        Repeater {
            model: root.items.length
            delegate: Rectangle {
                required property int index
                readonly property bool rowHidden: root.items[index]?.visible === false
                readonly property bool isFirst: index === root.firstShownIndex
                readonly property bool isLast: index === root.lastShownIndex
                Layout.fillWidth: true
                implicitHeight: rowHidden
                    ? 0
                    : Math.max(contentArea.implicitHeight, root.rowImplicitHeight(root.items[index]))
                        + root.itemVerticalPadding
                color: rowHidden ? "transparent" : root.bgcolor

                WindowGlass {
                    anchors.fill: parent
                    visible: !rowHidden
                    glassEnabled: root?.glass ?? false
                    topLeftRadius: parent.topLeftRadius
                    topRightRadius: parent.topRightRadius
                    bottomLeftRadius: parent.bottomLeftRadius
                    bottomRightRadius: parent.bottomRightRadius
                    tint: root?.bgcolor ?? "transparent"
                }
                topLeftRadius:     isFirst ? root.bigRadius : root.smallRadius
                topRightRadius:    isFirst ? root.bigRadius : root.smallRadius
                bottomLeftRadius:  isLast  ? root.bigRadius : root.smallRadius
                bottomRightRadius: isLast  ? root.bigRadius : root.smallRadius

                Component.onCompleted: {
                    const child = root.items[index]
                    if (child) {
                        child.parent = contentArea
                        child.Layout.fillWidth = true
                    }
                }

                ColumnLayout {
                    id: contentArea
                    anchors { fill: parent; margins: 8 }
                    spacing: 0
                }
            }
        }
    }
}
