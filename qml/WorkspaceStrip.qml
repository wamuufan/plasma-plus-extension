import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents

// Virtual desktop thumbnails (rows x columns) on any screen edge.
Item {
    id: workspaceStrip

    // Scene context
    required property var container
    readonly property var controller: container.controller
    required property var primaryLayer
    readonly property var targetScreen: container.targetScreen
    readonly property var expoArea: container.expoArea
    readonly property var stackModel: container.stackModel
    readonly property var desktopModel: container.desktopModel

    readonly property int cols: container.effDesktopCols
    readonly property int rows: container.effDesktopRows
    readonly property bool isSideRail: container.effectiveStripSide === 3 || container.effectiveStripSide === 4
    // KWin supports at most 25 desktops
    readonly property bool canAdd: container.opt.ShowAddDesktopButton && !container.opt.DynamicDesktops && container.desktopCount < 25
    readonly property bool canRemove: container.opt.ShowRemoveDesktopButtons && !container.opt.DynamicDesktops && container.desktopCount > 1
    readonly property real aspect: Math.max(1.0, targetScreen.geometry.width / Math.max(1, targetScreen.geometry.height))
    readonly property real appsShrink: container.showWorkspaceStripInApps ? container.appsProgress : 0.0

    readonly property real stripMaxH: Math.round(Kirigami.Units.gridUnit * 4.8)
    readonly property real stripMinH: Math.round(Kirigami.Units.gridUnit * 3.4)
    readonly property real availStripW: Math.max(160, primaryLayer.width - container.safeLeft - container.safeRight - primaryLayer.largeGap * 2)
    readonly property real railTop: primaryLayer.searchAtTop
                                    ? (primaryLayer.searchTopY + primaryLayer.searchHeight + primaryLayer.largeGap)
                                    : (container.safeTop + primaryLayer.smallGap)
    readonly property real railBottom: primaryLayer.searchAtBottom
                                       ? (primaryLayer.baseBottom + primaryLayer.smallGap + primaryLayer.searchHeight + primaryLayer.largeGap)
                                       : (primaryLayer.baseBottom + primaryLayer.smallGap)
    readonly property real availStripH: Math.max(120, primaryLayer.height - railTop - railBottom)

    function computeThumbSize(appsFactor) {
        if (isSideRail) {
            const gap = primaryLayer.largeGap
            const maxRailW = Math.max(Kirigami.Units.gridUnit * 6, primaryLayer.width * (cols > 1 ? 0.26 : 0.16))
            const targetW = Math.round(Kirigami.Units.gridUnit * 8.5) * (1.0 - appsFactor * 0.22) * container.workspaceStripScale
            const maxHByHeight = (availStripH - Math.max(0, rows - 1) * gap) / Math.max(1, rows)
            const maxWByHeight = maxHByHeight * aspect
            const maxWByWidth = (maxRailW - Math.max(0, cols - 1) * gap) / Math.max(1, cols)
            const w = Math.max(40, Math.floor(Math.min(targetW, maxWByWidth, maxWByHeight)))
            const h = Math.max(28, Math.round(w / aspect))
            return { w: w, h: h, gap: gap }
        }
        const gap = Math.max(4, Math.round(primaryLayer.largeGap - appsFactor * primaryLayer.smallGap))
        const targetH = (stripMaxH - appsFactor * (stripMaxH - stripMinH)) * container.workspaceStripScale
        const maxBandH = Math.max(Kirigami.Units.gridUnit * 3.2, primaryLayer.height * (rows > 1 ? 0.26 : 0.18))
        const maxHByHeight = (maxBandH - Math.max(0, rows - 1) * gap) / Math.max(1, rows)
        const maxWByWidth = (availStripW - Math.max(0, cols - 1) * gap) / Math.max(1, cols)
        const maxHByWidth = maxWByWidth / aspect
        const h = Math.max(28, Math.floor(Math.min(targetH, maxHByHeight, maxHByWidth)))
        const w = Math.max(40, Math.round(h * aspect))
        return { w: w, h: h, gap: gap }
    }

    readonly property var baseSize: computeThumbSize(0.0)
    readonly property real thumbW: baseSize.w
    readonly property real thumbH: baseSize.h
    readonly property real stripGap: baseSize.gap
    readonly property real appsTargetScale: container.showWorkspaceStripInApps ? 0.84 : 1.0
    readonly property real stripAppsScale: 1.0 - (appsShrink * 0.16)
    readonly property real appsTargetW: width * appsTargetScale
    readonly property real appsTargetH: height * appsTargetScale

    width: cols * thumbW + Math.max(0, cols - 1) * stripGap
    height: rows * thumbH + Math.max(0, rows - 1) * stripGap
    scale: stripAppsScale
    transformOrigin: {
        if (container.effectiveStripSide === 1) {
            return container.workspaceStripAlignment === 1
                   ? Item.TopLeft
                   : (container.workspaceStripAlignment === 2 ? Item.TopRight : Item.Top)
        }
        if (container.effectiveStripSide === 2) {
            return container.workspaceStripAlignment === 1
                   ? Item.BottomLeft
                   : (container.workspaceStripAlignment === 2 ? Item.BottomRight : Item.Bottom)
        }
        if (container.effectiveStripSide === 3) {
            return container.workspaceStripAlignment === 1
                   ? Item.TopLeft
                   : (container.workspaceStripAlignment === 2 ? Item.BottomLeft : Item.Left)
        }
        return container.workspaceStripAlignment === 1
               ? Item.TopRight
               : (container.workspaceStripAlignment === 2 ? Item.BottomRight : Item.Right)
    }

    x: {
        if (container.effectiveStripSide === 3) {
            return container.safeLeft + primaryLayer.largeGap + ((1.0 - container.ovFactor) * -Kirigami.Units.gridUnit * 2)
        }
        if (container.effectiveStripSide === 4) {
            return primaryLayer.width - container.safeRight - primaryLayer.largeGap - width + ((1.0 - container.ovFactor) * Kirigami.Units.gridUnit * 2)
        }
        if (container.workspaceStripAlignment === 1) {
            return container.safeLeft + primaryLayer.largeGap
        }
        if (container.workspaceStripAlignment === 2) {
            return primaryLayer.width - container.safeRight - primaryLayer.largeGap - width
        }
        return Math.round((primaryLayer.width - width) / 2)
    }
    y: {
        if (container.effectiveStripSide === 1) {
            const baseY = primaryLayer.searchAtTop
                          ? (primaryLayer.searchTopY + primaryLayer.searchHeight + primaryLayer.largeGap)
                          : (container.safeTop + primaryLayer.smallGap)
            return baseY + ((1.0 - container.ovFactor) * -Kirigami.Units.gridUnit * 2)
        }
        if (container.effectiveStripSide === 2) {
            const bottomAnchor = primaryLayer.searchAtBottom
                                 ? (primaryLayer.searchBottomY - primaryLayer.largeGap)
                                 : (primaryLayer.height - primaryLayer.baseBottom - primaryLayer.smallGap)
            return bottomAnchor - height + ((1.0 - container.ovFactor) * Kirigami.Units.gridUnit * 2)
        }
        if (container.workspaceStripAlignment === 1) {
            return railTop
        }
        if (container.workspaceStripAlignment === 2) {
            return railTop + Math.max(0, availStripH - height)
        }
        return railTop + Math.max(0, Math.round((availStripH - height) / 2))
    }
    z: 18
    property real searchDim: container.searching ? 0.35 : 1.0
    Behavior on searchDim { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
    readonly property real appsFade: container.showWorkspaceStripInApps ? 1.0 : Math.max(0.0, 1.0 - container.appsProgress)
    opacity: container.showWorkspaceStrip ? (container.ovFactor * searchDim * appsFade) : 0.0
    visible: container.showWorkspaceStrip && opacity > 0.01

    // Adds a desktop; dropping a window here moves it to the new one
    Rectangle {
        id: addButton
        visible: workspaceStrip.canAdd
        width: Math.round(Kirigami.Units.gridUnit * 1.9)
        height: width
        radius: Math.min(width / 2, container.plasmaCardRadius * 1.5)
        x: workspaceStrip.isSideRail
           ? (parent.width - width) / 2
           : (container.workspaceStripAlignment === 2 ? -width - workspaceStrip.stripGap : parent.width + workspaceStrip.stripGap)
        y: workspaceStrip.isSideRail
           ? (container.workspaceStripAlignment === 2 ? -height - workspaceStrip.stripGap : parent.height + workspaceStrip.stripGap)
           : (parent.height - height) / 2
        color: addDrop.containsDrag ? container.accentTint : (addMouse.containsMouse ? container.glassSurfaceStrong : container.glassSurface)
        border.width: addDrop.containsDrag ? 2 : 1
        border.color: addDrop.containsDrag ? container.accentBorder : (addMouse.containsMouse ? container.glassBorderHover : container.glassBorder)
        scale: addDrop.containsDrag ? 1.25 : 1.0
        Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.small
            height: width
            source: "list-add-symbolic"
            isMask: true
            color: container.sysText
        }

        MouseArea {
            id: addMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: container.addDesktop(null)
        }

        DropArea {
            id: addDrop
            anchors.fill: parent
            anchors.margins: -Kirigami.Units.smallSpacing
            keys: ["kwin-window"]
            onDropped: function(drop) {
                if (drop.source) {
                    container.addDesktop(drop.source)
                    drop.accept(Qt.MoveAction)
                }
            }
        }
    }

    Repeater {
        id: wsRepeater
        model: desktopModel

        delegate: Rectangle {
            id: wsThumb
            required property var desktop
            required property int index

            readonly property bool isCurrent: desktop === container.currentDesktop
            readonly property var coords: container.desktopCoords(index)
            x: coords.col * (workspaceStrip.thumbW + workspaceStrip.stripGap)
            y: coords.row * (workspaceStrip.thumbH + workspaceStrip.stripGap)
            width: workspaceStrip.thumbW
            height: workspaceStrip.thumbH
            radius: container.plasmaCardRadius
            clip: true
            color: container.glassSurface
            border.width: (isCurrent || wsDrop.containsDrag) ? 2 : 1
            border.color: (isCurrent || wsDrop.containsDrag)
                          ? container.accentBorder
                          : (hovered ? container.glassBorderHover : container.glassBorder)
            readonly property bool hovered: wsMouse.containsMouse || removeMouse.containsMouse
            z: hovered ? 1 : 0
            scale: wsDrop.containsDrag ? 1.12 : (wsMouse.pressed ? 0.96 : (hovered ? 1.05 : 1.0))

            Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

            // Live mini desktop + live windows scaled directly to thumbnail size (panel-gap free)
            Item {
                id: miniCanvas
                anchors.fill: parent
                anchors.margins: 2
                clip: true
                // Drawn through the texture below, which can round the corners
                visible: false
                layer.enabled: true
                layer.smooth: true
                layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * container.wallpaperSource.screenScale)),
                                           Math.max(1, Math.ceil(height * container.wallpaperSource.screenScale)))
                readonly property real areaX: expoArea.width > 0 ? expoArea.x : 0
                readonly property real areaY: expoArea.height > 0 ? expoArea.y : 0
                readonly property real areaW: expoArea.width > 0 ? expoArea.width : Math.max(1, targetScreen.geometry.width)
                readonly property real areaH: expoArea.height > 0 ? expoArea.height : Math.max(1, targetScreen.geometry.height)
                readonly property real scaleX: width / areaW
                readonly property real scaleY: height / areaH

                Repeater {
                    model: KWinComponents.WindowFilterModel {
                        activity: KWinComponents.Workspace.currentActivity
                        desktop: wsThumb.desktop
                        screenName: targetScreen.name
                        windowModel: stackModel
                        minimizedWindows: false
                        windowType: ~KWinComponents.WindowFilterModel.Dock &
                                    ~KWinComponents.WindowFilterModel.Notification &
                                    ~KWinComponents.WindowFilterModel.CriticalNotification
                    }
                    KWinComponents.WindowThumbnail {
                        wId: model.window.internalId
                        x: model.window.desktopWindow ? 0 : (model.window.x - targetScreen.geometry.x - miniCanvas.areaX) * miniCanvas.scaleX
                        y: model.window.desktopWindow ? 0 : (model.window.y - targetScreen.geometry.y - miniCanvas.areaY) * miniCanvas.scaleY
                        width: model.window.desktopWindow ? miniCanvas.width : Math.max(1, model.window.width * miniCanvas.scaleX)
                        height: model.window.desktopWindow ? miniCanvas.height : Math.max(1, model.window.height * miniCanvas.scaleY)
                        z: model.window.desktopWindow ? -1 : model.window.stackingOrder
                        visible: !model.window.minimized
                    }
                }
            }

            Kirigami.ShadowedTexture {
                anchors.fill: miniCanvas
                source: miniCanvas
                radius: Math.max(0, wsThumb.radius - 2)
                color: "transparent"
            }

            Rectangle {
                anchors.fill: parent
                radius: wsThumb.radius
                color: wsDrop.containsDrag
                       ? container.accentTint
                       : Qt.alpha(container.sysBg, wsThumb.isCurrent ? 0.08 : 0.28)
            }

            // Workspace label pill
            Rectangle {
                id: wsLblPill
                visible: container.opt.ShowWorkspaceLabels
                z: 1
                property bool editing: false
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Kirigami.Units.smallSpacing
                width: Math.min(parent.width - Kirigami.Units.largeSpacing,
                                (editing ? Math.max(nameLoader.implicitWidth, Kirigami.Units.gridUnit * 4) : wsLbl.implicitWidth) + Kirigami.Units.largeSpacing * 1.5)
                height: wsLbl.implicitHeight + Kirigami.Units.smallSpacing
                radius: container.plasmaFrameRadius
                color: container.glassSurfaceStrong
                border.width: editing ? 1 : 0
                border.color: container.sysFocus

                function finishEditing(save, text) {
                    if (!editing) {
                        return
                    }
                    editing = false
                    const name = text.trim()
                    if (save && name.length > 0 && name !== wsThumb.desktop.name) {
                        controller.renameDesktop(String(wsThumb.desktop.id), name)
                    }
                    container.forceActiveFocus()
                }

                Text {
                    id: wsLbl
                    visible: !wsLblPill.editing
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, wsThumb.width - Kirigami.Units.largeSpacing * 2)
                    text: wsThumb.desktop.name || ("Workspace " + (wsThumb.index + 1))
                    textFormat: Text.PlainText
                    font.family: Kirigami.Theme.smallFont.family
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.bold: wsThumb.isCurrent
                    color: container.sysText
                    elide: Text.ElideRight
                }

                Loader {
                    id: nameLoader
                    anchors.fill: parent
                    anchors.leftMargin: Kirigami.Units.smallSpacing
                    anchors.rightMargin: Kirigami.Units.smallSpacing
                    // Unloaded a moment later: the input may be the one that ended the editing
                    active: wsLblPill.editing || unloadTimer.running
                    visible: wsLblPill.editing
                    Timer {
                        id: unloadTimer
                        interval: 1
                    }
                    Connections {
                        target: wsLblPill
                        function onEditingChanged() {
                            unloadTimer.restart()
                        }
                    }
                    onLoaded: {
                        item.forceActiveFocus()
                        item.selectAll()
                    }
                    sourceComponent: TextInput {
                        id: wsNameInput
                        text: wsThumb.desktop.name
                        horizontalAlignment: TextInput.AlignHCenter
                        verticalAlignment: TextInput.AlignVCenter
                        font: wsLbl.font
                        color: container.sysText
                        selectionColor: container.sysAccent
                        selectedTextColor: container.sysHighlightText
                        clip: true
                        maximumLength: 60
                        onActiveFocusChanged: {
                            if (!activeFocus) {
                                wsLblPill.finishEditing(true, text)
                            }
                        }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                wsLblPill.finishEditing(true, text)
                                event.accepted = true
                            } else if (event.key === Qt.Key_Escape) {
                                wsLblPill.finishEditing(false, text)
                                event.accepted = true
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: container.opt.AllowDesktopRename && !wsLblPill.editing
                    cursorShape: Qt.PointingHandCursor
                    // Never closes the overview: this may be the first half of a double click
                    onClicked: container.setScreenDesktop(wsThumb.desktop)
                    onDoubleClicked: wsLblPill.editing = true
                }
            }

            MouseArea {
                id: wsMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (controller.appsMode) {
                        container.setScreenDesktop(wsThumb.desktop)
                        controller.closeAppsMode()
                    } else if (wsThumb.isCurrent && container.opt.CloseOnCurrentDesktopClick) {
                        controller.deactivate()
                    } else {
                        container.setScreenDesktop(wsThumb.desktop)
                    }
                }
            }

            Rectangle {
                id: removeButton
                z: 2
                visible: workspaceStrip.canRemove && wsThumb.hovered && !controller.windowDragActive && !wsLblPill.editing
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Kirigami.Units.smallSpacing
                width: Kirigami.Units.iconSizes.smallMedium
                height: width
                radius: width / 2
                color: removeMouse.containsMouse ? container.sysAccent : container.glassSurfaceStrong
                border.width: 1
                border.color: container.glassBorder

                Loader {
                    anchors.centerIn: parent
                    width: Math.round(parent.width * 0.6)
                    height: width
                    active: removeButton.visible
                    sourceComponent: Kirigami.Icon {
                        source: "window-close-symbolic"
                        isMask: true
                        color: removeMouse.containsMouse ? container.sysHighlightText : container.sysText
                    }
                }

                MouseArea {
                    id: removeMouse
                    anchors.fill: parent
                    enabled: parent.visible
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: controller.removeDesktop(String(wsThumb.desktop.id))
                }
            }

            DropArea {
                id: wsDrop
                anchors.fill: parent
                keys: ["kwin-window"]
                onDropped: function(drop) {
                    if (drop.source && wsThumb.desktop) {
                        drop.source.desktops = [wsThumb.desktop]
                        drop.accept(Qt.MoveAction)
                    }
                }
            }
        }
    }
}
