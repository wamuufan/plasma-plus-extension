import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// The right-click menu of the scene, used for windows, applications, folders and search results.
//
// open() takes a list of entries: { label, icon, checked, run: function } or { isSeparator: true }.
Item {
    id: sceneMenu

    required property var container

    property bool isOpen: false
    property var entries: []
    property int currentIndex: -1
    property real menuX: 0
    property real menuY: 0

    anchors.fill: parent
    z: 95
    visible: isOpen

    function open(x, y, newEntries) {
        // No separators at the ends or next to each other
        const list = []
        for (const entry of newEntries) {
            if (!entry.isSeparator || (list.length > 0 && !list[list.length - 1].isSeparator)) {
                list.push(entry)
            }
        }
        if (list.length > 0 && list[list.length - 1].isSeparator) {
            list.pop()
        }
        if (list.length === 0) {
            close()
            return
        }
        currentIndex = -1
        menuX = x
        menuY = y
        entries = list
        isOpen = true
        container.forceActiveFocus()
    }

    function close() {
        isOpen = false
    }

    function select(step) {
        let next = currentIndex
        for (let i = 0; i < entries.length; ++i) {
            next = (next + step + entries.length) % entries.length
            if (next < 0 || !entries[next].isSeparator) {
                break
            }
        }
        currentIndex = Math.max(0, next)
        const item = menuRepeater.itemAt(currentIndex)
        if (item) {
            menuFlickable.contentY = Math.max(0, Math.min(Math.max(0, menuFlickable.contentHeight - menuFlickable.height),
                                                          Math.min(item.y, Math.max(menuFlickable.contentY, item.y + item.height - menuFlickable.height))))
        }
    }

    function trigger(index) {
        const entry = entries[index]
        if (!entry || entry.isSeparator) {
            return
        }
        close()
        // The action may destroy the item that was clicked, so let the click finish first
        Qt.callLater(entry.run)
    }

    function handleKey(event) {
        if (event.key === Qt.Key_Escape) {
            close()
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            select(1)
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            select(currentIndex < 0 ? 0 : -1)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            trigger(currentIndex)
        }
        event.accepted = true
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: function(mouse) {
            mouse.accepted = true
            sceneMenu.close()
        }
        onWheel: function(wheel) {
            wheel.accepted = true
            sceneMenu.close()
        }
    }

    Rectangle {
        id: panel
        readonly property real rowHeight: Math.max(32, Kirigami.Units.gridUnit * 1.9)
        readonly property real sepHeight: Kirigami.Units.smallSpacing * 2 + 1
        readonly property real contentPad: Kirigami.Units.smallSpacing * 2
        width: Math.min(parent.width - 16, Kirigami.Units.gridUnit * 17)
        height: Math.min(Math.max(rowHeight + contentPad * 2, parent.height - 24), menuColumn.implicitHeight + contentPad * 2)
        x: Math.max(8, Math.min(parent.width - width - 8, sceneMenu.menuX))
        y: Math.max(8, Math.min(parent.height - height - 8, sceneMenu.menuY))
        radius: container.plasmaPopupRadius
        color: container.menuSurface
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
            anchors.margins: panel.contentPad
            contentWidth: width
            contentHeight: menuColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: menuColumn
                width: menuFlickable.width
                spacing: 2

                Repeater {
                    id: menuRepeater
                    model: sceneMenu.entries

                    delegate: Item {
                        id: menuEntry
                        required property var modelData
                        required property int index
                        readonly property bool isSep: modelData.isSeparator === true
                        readonly property bool isCurrent: !isSep && sceneMenu.currentIndex === index
                        width: menuColumn.width
                        height: isSep ? panel.sepHeight : panel.rowHeight

                        Rectangle {
                            visible: menuEntry.isSep
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: Kirigami.Units.smallSpacing
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                            height: 1
                            color: container.glassBorder
                        }

                        Rectangle {
                            visible: !menuEntry.isSep
                            anchors.fill: parent
                            radius: container.plasmaFrameRadius
                            color: rowMouse.pressed ? container.accentTint : (menuEntry.isCurrent ? container.glassHover : "transparent")
                            border.width: menuEntry.isCurrent ? 1 : 0
                            border.color: rowMouse.pressed ? container.accentBorder : container.glassBorder

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Kirigami.Units.largeSpacing
                                anchors.rightMargin: Kirigami.Units.largeSpacing
                                spacing: Kirigami.Units.largeSpacing

                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                                    source: menuEntry.modelData.checked === true ? "checkmark" : (menuEntry.modelData.icon || "")
                                    color: container.sysText
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: menuEntry.modelData.label || ""
                                    textFormat: Text.PlainText
                                    font: Kirigami.Theme.defaultFont
                                    color: container.sysText
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: rowMouse
                                anchors.fill: parent
                                enabled: !menuEntry.isSep
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPositionChanged: sceneMenu.currentIndex = menuEntry.index
                                onClicked: sceneMenu.trigger(menuEntry.index)
                            }
                        }
                    }
                }
            }
        }
    }
}
