import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Popup with the contents of one App Grid folder.
Item {
    id: folderPopupOverlay

    // Scene context
    required property var container
    readonly property var controller: container.controller
    required property var appGridStage
    readonly property var appPages: appGridStage.appPages
    property alias folderPopup: folderPopup
    property alias folderTitleInput: folderTitleInput
    property alias folderPagesList: folderPagesList
    property alias folderScrollView: folderScrollView
    property alias folderPointerArea: folderPointerArea

    property bool ready: false // so that the very first folder fades in as well
    Component.onCompleted: ready = true
    readonly property bool isOpen: ready && appGridStage.openFolderId !== "" && !container.searching

    // Scrolls to an application selected with the keyboard
    function showIndex(index) {
        if (container.folderViewMode === 0) {
            folderPagesList.currentIndex = Math.floor(index / folderPopup.itemsPerFolderPage)
        } else {
            const top = Math.floor(index / folderPopup.folderCols) * folderPopup.cellH
            folderScrollView.contentY = Math.max(0, Math.min(top, Math.max(folderScrollView.contentY, top + folderPopup.cellH - folderScrollView.height)))
        }
    }
    opacity: isOpen ? 1.0 : 0.0
    visible: opacity > 0.01
    onVisibleChanged: {
        if (visible && appGridStage.pendingFocusFolderTitle) {
            appGridStage.pendingFocusFolderTitle = false
            Qt.callLater(function() {
                folderTitleInput.forceActiveFocus()
                folderTitleInput.selectAll()
            })
        }
    }

    Behavior on opacity { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

    // Reaches the edges of the screen, not only those of the grid
    Rectangle {
        x: -appGridStage.x
        y: -appGridStage.y
        width: container.width
        height: container.height
        color: Qt.alpha(container.sysBg, container.opt.FolderDimPct / 100.0)
    }

    MouseArea {
        anchors.fill: parent
        onClicked: {
            appGridStage.commitFolderTitle()
            appGridStage.openFolderId = ""
        }
        onWheel: function(wheel) {
            wheel.accepted = true
        }
    }

    Rectangle {
        id: folderPopup
        x: container.opt.FolderPopupPosition === 1
           ? Math.max(8, Math.min(folderPopupOverlay.width - width - 8, Math.round(appGridStage.openFolderOriginX - width / 2)))
           : Math.round((folderPopupOverlay.width - width) / 2)
        y: container.opt.FolderPopupPosition === 1
           ? Math.max(8, Math.min(folderPopupOverlay.height - height - 8, Math.round(appGridStage.openFolderOriginY - height / 2)))
           : Math.round((folderPopupOverlay.height - height) / 2)
        z: 45
        readonly property int folderCols: container.opt.FolderColumns
        readonly property int folderRows: container.opt.FolderRows
        readonly property int itemsPerFolderPage: folderCols * folderRows
        readonly property int folderPageCount: Math.max(1, Math.ceil(appGridStage.openFolderApps.length / itemsPerFolderPage))
        readonly property real iconExtent: Math.round(Kirigami.Units.iconSizes.large * container.opt.FolderIconScalePct / 100.0)
        readonly property real extraIconSpace: Math.max(0, iconExtent - Kirigami.Units.iconSizes.large)
        readonly property real cellW: Math.round(Kirigami.Units.gridUnit * 6.4 + extraIconSpace)
        readonly property real cellH: Math.round(Kirigami.Units.gridUnit * 6.0 + extraIconSpace)
        readonly property real dotsReserveH: container.folderViewMode === 0 ? Kirigami.Units.gridUnit * 1.4 : 0

        onFolderPageCountChanged: {
            if (folderPagesList.currentIndex >= folderPageCount) {
                folderPagesList.currentIndex = Math.max(0, folderPageCount - 1)
            }
        }

        width: Math.min(appGridStage.width * 0.90, folderCols * cellW + Kirigami.Units.largeSpacing * 4)
        height: Math.min(appGridStage.height * 0.88, folderHeader.height + Kirigami.Units.largeSpacing * 5 + folderRows * cellH + dotsReserveH)
        radius: container.plasmaPopupRadius
        color: container.menuSurface // the grid behind it must not shine through the names
        border.width: appGridStage.folderDragOutside ? 2 : 1
        border.color: appGridStage.folderDragOutside ? container.accentBorder : container.glassBorder
        scale: folderPopupOverlay.isOpen ? 1.0 : 0.92

        Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

        // Absorb clicks/wheel inside popup so backdrop doesn't dismiss it
        MouseArea {
            anchors.fill: parent
            onWheel: function(wheel) {
                if (container.folderViewMode === 0) {
                    appGridStage.handleFolderWheel(wheel)
                } else {
                    wheel.accepted = true
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing * 2
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                id: folderHeader
                Layout.fillWidth: true
                height: Math.max(32, Kirigami.Units.gridUnit * 2)
                spacing: Kirigami.Units.smallSpacing

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: folderHeader.height
                    radius: container.plasmaFrameRadius
                    color: folderTitleInput.activeFocus ? container.glassSurface : "transparent"
                    border.width: folderTitleInput.activeFocus ? 1 : 0
                    border.color: container.sysFocus

                    TextInput {
                        id: folderTitleInput
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                        anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                        verticalAlignment: TextInput.AlignVCenter
                        horizontalAlignment: TextInput.AlignHCenter
                        font.family: Kirigami.Theme.defaultFont.family
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.15
                        font.bold: true
                        color: container.sysText
                        selectionColor: container.sysAccent
                        selectedTextColor: container.sysHighlightText
                        clip: true
                        text: appGridStage.openFolderName
                        onEditingFinished: appGridStage.commitFolderTitle()
                        Keys.onReturnPressed: {
                            appGridStage.commitFolderTitle()
                            container.forceActiveFocus()
                        }
                        Keys.onEnterPressed: {
                            appGridStage.commitFolderTitle()
                            container.forceActiveFocus()
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                    radius: container.plasmaFrameRadius
                    color: renameBtnMouse.containsMouse ? container.glassHover : "transparent"

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.small
                        height: Kirigami.Units.iconSizes.small
                        source: "edit-rename"
                        isMask: true
                        color: container.sysText
                    }

                    MouseArea {
                        id: renameBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            folderTitleInput.forceActiveFocus()
                            folderTitleInput.selectAll()
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                    radius: container.plasmaFrameRadius
                    color: closeFolderBtnMouse.containsMouse ? container.glassHover : "transparent"

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.small
                        height: Kirigami.Units.iconSizes.small
                        source: "window-close-symbolic"
                        isMask: true
                        color: container.sysText
                    }

                    MouseArea {
                        id: closeFolderBtnMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            appGridStage.commitFolderTitle()
                            appGridStage.openFolderId = ""
                        }
                    }
                }
            }

            // Fixed-size Folder Content Container (Paginated OR Single-page Scrollable)
            Item {
                id: folderContentContainer
                Layout.fillWidth: true
                Layout.fillHeight: true

                // Mode 0: Paginated Folder View
                ListView {
                    id: folderPagesList
                    anchors.fill: parent
                    anchors.bottomMargin: folderPopup.dotsReserveH
                    visible: container.folderViewMode === 0
                    orientation: container.isVerticalAppGrid ? ListView.Vertical : ListView.Horizontal
                    interactive: false
                    snapMode: ListView.SnapOneItem
                    highlightRangeMode: ListView.StrictlyEnforceRange
                    highlightMoveDuration: container.mainDuration
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    model: folderPopup.folderPageCount

                    delegate: Item {
                        id: folderPageDelegate
                        required property int index
                        width: folderPagesList.width
                        height: folderPagesList.height

                        readonly property int startIdx: folderPageDelegate.index * folderPopup.itemsPerFolderPage
                        readonly property int countOnPage: Math.max(0, Math.min(folderPopup.itemsPerFolderPage, appGridStage.openFolderApps.length - startIdx))

                        Grid {
                            anchors.centerIn: parent
                            width: folderPopup.folderCols * folderPopup.cellW
                            height: folderPopup.folderRows * folderPopup.cellH
                            columns: folderPopup.folderCols

                            move: Transition {
                                NumberAnimation {
                                    properties: "x,y"
                                    duration: container.quickDuration
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Repeater {
                                model: folderPageDelegate.countOnPage

                                delegate: Item {
                                    id: pagedFolderAppTile
                                    required property int index
                                    readonly property int appIndex: folderPageDelegate.startIdx + index
                                    readonly property var appEntry: appGridStage.openFolderApps[appIndex] || ({})
                                    readonly property bool isBeingDragged: appGridStage.folderDragIndex === appIndex
                                    readonly property bool isHovered: appGridStage.folderHoveredIndex === appIndex || appGridStage.folderKeyIndex === appIndex
                                    readonly property bool isPressedTile: folderPointerArea.pressed && folderPointerArea.pressIdx === appIndex && appGridStage.folderDragIndex < 0

                                    width: folderPopup.cellW
                                    height: folderPopup.cellH

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: Kirigami.Units.smallSpacing
                                        radius: container.plasmaCardRadius
                                        opacity: pagedFolderAppTile.isBeingDragged ? 0.22 : 1.0
                                        color: pagedFolderAppTile.isBeingDragged
                                               ? container.glassSurfaceSubtle
                                               : (pagedFolderAppTile.isPressedTile
                                                  ? container.accentTint
                                                  : (pagedFolderAppTile.isHovered ? container.glassHover : "transparent"))
                                        border.width: (pagedFolderAppTile.isBeingDragged || pagedFolderAppTile.isHovered) ? 1 : 0
                                        border.color: pagedFolderAppTile.isBeingDragged
                                                      ? container.sysFocus
                                                      : (pagedFolderAppTile.isHovered ? Qt.alpha(container.sysHover, 0.55) : "transparent")
                                        scale: pagedFolderAppTile.isPressedTile ? 0.97 : (pagedFolderAppTile.isHovered ? 1.03 : 1.0)

                                        Behavior on color { ColorAnimation { duration: container.quickDuration } }
                                        Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

                                        Column {
                                            anchors.centerIn: parent
                                            width: parent.width - Kirigami.Units.largeSpacing * 2
                                            spacing: Kirigami.Units.smallSpacing * 2

                                            Kirigami.Icon {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: folderPopup.iconExtent
                                                height: folderPopup.iconExtent
                                                source: pagedFolderAppTile.appEntry.iconName || "application-x-executable"
                                            }

                                            Text {
                                                width: parent.width
                                                horizontalAlignment: Text.AlignHCenter
                                                text: pagedFolderAppTile.appEntry.name || ""
                                                font: Kirigami.Theme.smallFont
                                                color: container.sysText
                                                elide: Text.ElideRight
                                                maximumLineCount: 2
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Rectangle {
                                            anchors.top: parent.top
                                            anchors.right: parent.right
                                            anchors.margins: Kirigami.Units.smallSpacing
                                            width: Kirigami.Units.iconSizes.smallMedium
                                            height: Kirigami.Units.iconSizes.smallMedium
                                            radius: container.plasmaFrameRadius
                                            visible: appGridStage.folderHoveredIndex === pagedFolderAppTile.appIndex && appGridStage.folderDragIndex < 0
                                            color: (pagedFolderAppTile.isHovered && appGridStage.folderHoveredRemoveBtn) ? container.glassPressed : container.glassSurfaceStrong
                                            border.width: 1
                                            border.color: container.glassBorder

                                            Kirigami.Icon {
                                                anchors.centerIn: parent
                                                width: Kirigami.Units.iconSizes.small
                                                height: Kirigami.Units.iconSizes.small
                                                source: "list-remove-symbolic"
                                                isMask: true
                                                color: container.sysText
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Folder pagination dots (when folderViewMode === 0)
                Row {
                    id: folderDotsRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    z: 8
                    spacing: Kirigami.Units.largeSpacing
                    visible: container.folderViewMode === 0 && folderPopup.folderPageCount > 1

                    Repeater {
                        model: folderPopup.folderPageCount

                        Rectangle {
                            required property int index
                            readonly property bool isActive: index === folderPagesList.currentIndex
                            width: isActive ? Kirigami.Units.gridUnit * 1.1 : Kirigami.Units.smallSpacing * 2
                            height: Kirigami.Units.smallSpacing * 2
                            radius: height / 2
                            color: isActive
                                   ? container.sysAccent
                                   : Qt.alpha(container.sysText, fDotMouse.containsMouse ? 0.65 : 0.34)

                            Behavior on width { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: container.quickDuration } }

                            MouseArea {
                                id: fDotMouse
                                anchors.fill: parent
                                anchors.margins: -Kirigami.Units.smallSpacing
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: folderPagesList.currentIndex = index
                            }
                        }
                    }
                }

                // Mode 1: Single-Page Scrollable Folder View
                Flickable {
                    id: folderScrollView
                    anchors.fill: parent
                    visible: container.folderViewMode === 1
                    clip: true
                    contentWidth: width
                    contentHeight: folderScrollGrid.height
                    boundsBehavior: Flickable.StopAtBounds

                    Grid {
                        id: folderScrollGrid
                        anchors.horizontalCenter: parent.horizontalCenter
                        columns: folderPopup.folderCols

                        move: Transition {
                            NumberAnimation {
                                properties: "x,y"
                                duration: container.quickDuration
                                easing.type: Easing.OutCubic
                            }
                        }

                        Repeater {
                            model: appGridStage.openFolderApps.length

                            delegate: Item {
                                id: scrollFolderAppTile
                                required property int index
                                readonly property var appEntry: appGridStage.openFolderApps[index] || ({})
                                readonly property bool isBeingDragged: appGridStage.folderDragIndex === index
                                readonly property bool isHovered: appGridStage.folderHoveredIndex === index || appGridStage.folderKeyIndex === index
                                readonly property bool isPressedTile: folderPointerArea.pressed && folderPointerArea.pressIdx === index && appGridStage.folderDragIndex < 0

                                width: folderPopup.cellW
                                height: folderPopup.cellH

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: Kirigami.Units.smallSpacing
                                    radius: container.plasmaCardRadius
                                    opacity: scrollFolderAppTile.isBeingDragged ? 0.22 : 1.0
                                    color: scrollFolderAppTile.isBeingDragged
                                           ? container.glassSurfaceSubtle
                                           : (scrollFolderAppTile.isPressedTile
                                              ? container.accentTint
                                              : (scrollFolderAppTile.isHovered ? container.glassHover : "transparent"))
                                    border.width: (scrollFolderAppTile.isBeingDragged || scrollFolderAppTile.isHovered) ? 1 : 0
                                    border.color: scrollFolderAppTile.isBeingDragged
                                                  ? container.sysFocus
                                                  : (scrollFolderAppTile.isHovered ? Qt.alpha(container.sysHover, 0.55) : "transparent")
                                    scale: scrollFolderAppTile.isPressedTile ? 0.97 : (scrollFolderAppTile.isHovered ? 1.03 : 1.0)

                                    Behavior on color { ColorAnimation { duration: container.quickDuration } }
                                    Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - Kirigami.Units.largeSpacing * 2
                                        spacing: Kirigami.Units.smallSpacing * 2

                                        Kirigami.Icon {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: folderPopup.iconExtent
                                            height: folderPopup.iconExtent
                                            source: scrollFolderAppTile.appEntry.iconName || "application-x-executable"
                                        }

                                        Text {
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: scrollFolderAppTile.appEntry.name || ""
                                            font: Kirigami.Theme.smallFont
                                            color: container.sysText
                                            elide: Text.ElideRight
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                        }
                                    }

                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: Kirigami.Units.smallSpacing
                                        width: Kirigami.Units.iconSizes.smallMedium
                                        height: Kirigami.Units.iconSizes.smallMedium
                                        radius: container.plasmaFrameRadius
                                        visible: appGridStage.folderHoveredIndex === scrollFolderAppTile.index && appGridStage.folderDragIndex < 0
                                        color: (scrollFolderAppTile.isHovered && appGridStage.folderHoveredRemoveBtn) ? container.glassPressed : container.glassSurfaceStrong
                                        border.width: 1
                                        border.color: container.glassBorder

                                        Kirigami.Icon {
                                            anchors.centerIn: parent
                                            width: Kirigami.Units.iconSizes.small
                                            height: Kirigami.Units.iconSizes.small
                                            source: "list-remove-symbolic"
                                            isMask: true
                                            color: container.sysText
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Single pointer-grab MouseArea for folder items (works seamlessly in both modes)
                MouseArea {
                    id: folderPointerArea
                    anchors.fill: parent
                    anchors.bottomMargin: folderPopup.dotsReserveH
                    z: 5
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                    cursorShape: appGridStage.folderDragIndex >= 0
                                 ? Qt.ClosedHandCursor
                                 : (appGridStage.folderHoveredIndex >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor)

                    property real pressX: 0
                    property real pressY: 0
                    property bool dragStarted: false
                    property int pressIdx: -1
                    property var pressApp: ({})
                    property var pressHit: null

                    onWheel: function(wheel) {
                        if (container.folderViewMode === 0) {
                            appGridStage.handleFolderWheel(wheel)
                        } else {
                            wheel.accepted = false
                        }
                    }

                    onExited: {
                        appGridStage.folderHoveredIndex = -1
                        appGridStage.folderHoveredRemoveBtn = false
                    }

                    onPressed: function(mouse) {
                        if (dragStarted) {
                            return // another button while an icon is being dragged
                        }
                        const hit = appGridStage.folderHitAt(mouse.x, mouse.y)
                        if (mouse.button === Qt.RightButton) {
                            pressIdx = -1
                            if (hit) {
                                const pos = mapToItem(container, mouse.x, mouse.y)
                                container.menu.open(pos.x, pos.y, container.appMenuEntries(appGridStage.openFolderApps[hit.idx].id))
                            }
                            return
                        }
                        pressX = mouse.x
                        pressY = mouse.y
                        pressHit = hit
                        if (hit) {
                            pressIdx = hit.idx
                            pressApp = appGridStage.openFolderApps[hit.idx] || ({})
                        } else {
                            pressIdx = -1
                            pressApp = ({})
                        }
                    }

                    onPositionChanged: function(mouse) {
                        appGridStage.folderKeyIndex = -1
                        if (pressed && pressIdx >= 0) {
                            const stagePt = mapToItem(appGridStage, mouse.x, mouse.y)
                            if (!dragStarted) {
                                if ((mouse.buttons & Qt.LeftButton) && Math.hypot(mouse.x - pressX, mouse.y - pressY) >= container.opt.DragStartDistance) {
                                    dragStarted = true
                                    appGridStage.startFolderDrag(pressIdx, pressApp, stagePt.x, stagePt.y, mouse.x, mouse.y)
                                }
                            } else {
                                appGridStage.updateFolderDrag(stagePt.x, stagePt.y, mouse.x, mouse.y)
                            }
                            return
                        }
                        const hit = appGridStage.folderHitAt(mouse.x, mouse.y)
                        appGridStage.folderHoveredIndex = hit ? hit.idx : -1
                        appGridStage.folderHoveredRemoveBtn = appGridStage.isInsideFolderRemoveCorner(hit, mouse.x, mouse.y)
                    }

                    onReleased: function(mouse) {
                        if (dragStarted && (mouse.buttons & Qt.LeftButton)) {
                            return // some other button; the drag goes on
                        }
                        if (dragStarted) {
                            dragStarted = false
                            pressIdx = -1
                            pressHit = null
                            appGridStage.finishFolderDrag()
                            return
                        }
                        if (pressIdx >= 0 && containsMouse && appGridStage.openFolderId !== "") {
                            const hit = appGridStage.folderHitAt(mouse.x, mouse.y)
                            if (hit && hit.idx === pressIdx) {
                                if (appGridStage.isInsideFolderRemoveCorner(hit, mouse.x, mouse.y)) {
                                    controller.appsModel.removeAppFromFolder(appGridStage.openFolderId, pressApp.id || "", appPages.currentIndex)
                                } else {
                                    container.openApp(pressApp.id || "", mouse.button === Qt.MiddleButton || Boolean(mouse.modifiers & Qt.ControlModifier))
                                }
                            }
                        }
                        pressIdx = -1
                        pressHit = null
                    }

                    onCanceled: {
                        pressIdx = -1
                        pressHit = null
                        if (dragStarted) {
                            dragStarted = false
                            appGridStage.cancelFolderDrag()
                        }
                    }
                }
            }
        }
    }
}
