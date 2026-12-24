import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Right-click menu for App Grid tiles and pages.
Item {
    id: gridContextMenuOverlay

    // Scene context
    required property var container
    required property var appGridStage

    anchors.fill: parent
    z: 70
    visible: appGridStage.contextMenuOpen

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: function(mouse) {
            mouse.accepted = true
            appGridStage.closeContextMenu()
        }
        onWheel: function(wheel) {
            wheel.accepted = true
            appGridStage.closeContextMenu()
        }
    }

    Rectangle {
        id: gridContextMenu
        readonly property real rowHeight: Math.max(32, Kirigami.Units.gridUnit * 1.9)
        readonly property real sepHeight: Kirigami.Units.smallSpacing * 2 + 1
        readonly property real contentPad: Kirigami.Units.smallSpacing * 2
        readonly property real maxMenuHeight: Math.max(rowHeight + contentPad * 2, parent.height - 24)
        width: Math.min(parent.width - 16, Kirigami.Units.gridUnit * 17)
        height: Math.min(maxMenuHeight, menuColumn.implicitHeight + contentPad * 2)
        x: Math.max(8, Math.min(parent.width - width - 8, appGridStage.contextMenuX))
        y: Math.max(8, Math.min(parent.height - height - 8, appGridStage.contextMenuY))
        radius: container.plasmaPopupRadius
        color: container.glassSurfaceStrong
        border.width: 1
        border.color: container.glassBorder
        clip: true

        // Absorb clicks and out-of-bounds wheel events inside the menu panel
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: function(mouse) { mouse.accepted = true }
            onWheel: function(wheel) { wheel.accepted = true }
        }

        Flickable {
            id: menuFlickable
            anchors.fill: parent
            anchors.margins: gridContextMenu.contentPad
            contentWidth: width
            contentHeight: menuColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: menuColumn
                width: menuFlickable.width
                spacing: 2

                Repeater {
                    model: appGridStage.contextMenuItems

                    delegate: Item {
                        id: menuEntryItem
                        required property var modelData
                        readonly property bool isSep: modelData && modelData.isSeparator === true
                        width: menuColumn.width
                        height: isSep ? gridContextMenu.sepHeight : gridContextMenu.rowHeight

                        Rectangle {
                            visible: menuEntryItem.isSep
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: Kirigami.Units.smallSpacing
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                            height: 1
                            color: container.glassBorder
                        }

                        Rectangle {
                            visible: !menuEntryItem.isSep
                            anchors.fill: parent
                            radius: container.plasmaFrameRadius
                            color: menuRowMouse.pressed
                                   ? container.accentTint
                                   : (menuRowMouse.containsMouse ? container.glassHover : "transparent")
                            border.width: menuRowMouse.containsMouse ? 1 : 0
                            border.color: menuRowMouse.pressed ? container.accentBorder : container.glassBorder

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Kirigami.Units.largeSpacing
                                anchors.rightMargin: Kirigami.Units.largeSpacing
                                spacing: Kirigami.Units.largeSpacing

                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                    source: (menuEntryItem.modelData && menuEntryItem.modelData.icon) ? menuEntryItem.modelData.icon : ""
                                    visible: source !== ""
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: (menuEntryItem.modelData && menuEntryItem.modelData.label) ? menuEntryItem.modelData.label : ""
                                    font: Kirigami.Theme.defaultFont
                                    color: container.sysText
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: menuRowMouse
                                anchors.fill: parent
                                enabled: !menuEntryItem.isSep
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: appGridStage.executeContextMenuAction(menuEntryItem.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
