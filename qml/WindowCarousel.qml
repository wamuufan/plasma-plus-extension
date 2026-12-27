import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import org.kde.kwin.private.effects

// Per-desktop window heaps of the primary screen, laid out as a 2D carousel.
Item {
    id: overviewContentGroup

    // Scene context
    required property var container
    readonly property var controller: container.controller
    required property var primaryLayer
    readonly property var targetScreen: container.targetScreen
    readonly property var stackModel: container.stackModel
    readonly property var desktopModel: container.desktopModel

    anchors.fill: parent
    property bool dragActive: false
    z: dragActive ? 24 : 10
    readonly property bool returningToDesktop: !controller.overviewActive
                                               || (controller.gestureInProgress && !(controller.appsGestureInProgress === true) && !controller.appsMode)
    readonly property real desktopReturnOpacity: returningToDesktop ? (1.0 - container.ovFactor) : 0.0
    readonly property real rawOpacity: !container.searching
                                     ? Math.max(desktopReturnOpacity, container.windowStageAppsFade)
                                     : desktopReturnOpacity
    opacity: rawOpacity < 0.005 ? 0.0 : rawOpacity
    visible: true
    enabled: !container.searching && container.windowStageAppsFade > 0.05 && !controller.appsMode

    readonly property real sidePeekGap: container.opt.DesktopGap
    readonly property real stageX: primaryLayer.stageLeft
    readonly property real stageY: primaryLayer.stageTop
    readonly property real stageW: Math.max(1, primaryLayer.width - primaryLayer.stageLeft - primaryLayer.stageRight)
    readonly property real stageH: Math.max(1, primaryLayer.height - primaryLayer.stageTop - primaryLayer.stageBottom)
    readonly property real strideX: stageW + sidePeekGap
    readonly property real strideY: stageH + sidePeekGap

    property bool carouselInitialized: false
    readonly property var curCoords: container.desktopCoords(container.currentDesktopIndex)
    property real carouselCol: curCoords.col + ((container.desktopGesturing && !(container.effDesktopRows > 1 && container.effDesktopCols === 1)) ? container.desktopGestureDelta : 0)
    property real carouselRow: curCoords.row + ((container.desktopGesturing && (container.effDesktopRows > 1 && container.effDesktopCols === 1)) ? container.desktopGestureDelta : 0)
    Behavior on carouselCol {
        enabled: overviewContentGroup.carouselInitialized
                 && !container.desktopGesturing
                 && container.switchDuration > 0
        NumberAnimation {
            duration: container.switchDuration
            easing.type: container.mainEasing
        }
    }
    Behavior on carouselRow {
        enabled: overviewContentGroup.carouselInitialized
                 && !container.desktopGesturing
                 && container.switchDuration > 0
        NumberAnimation {
            duration: container.switchDuration
            easing.type: container.mainEasing
        }
    }
    Component.onCompleted: carouselInitialized = true

    // Heap of the current desktop, for the arrow keys
    property var currentHeap: null

    function handleKey(event) {
        const heap = currentHeap
        if (!heap || heap.count === 0) {
            return false
        }
        switch (event.key) {
        case Qt.Key_Left:
            return heap.selectNextItem(WindowHeap.Direction.Left)
        case Qt.Key_Right:
            return heap.selectNextItem(WindowHeap.Direction.Right)
        case Qt.Key_Up:
            return heap.selectNextItem(WindowHeap.Direction.Up)
        case Qt.Key_Down:
            return heap.selectNextItem(WindowHeap.Direction.Down)
        case Qt.Key_Home:
            return heap.selectLastItem(WindowHeap.Direction.Left)
        case Qt.Key_End:
            return heap.selectLastItem(WindowHeap.Direction.Right)
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (heap.selectedIndex < 0 || !heap.selectedWindow) {
                return false
            }
            container.activateWindow(heap.selectedWindow)
            return true
        case Qt.Key_Delete:
            if (heap.selectedIndex < 0 || !heap.selectedWindow || !heap.selectedWindow.closeable) {
                return false
            }
            heap.selectedWindow.closeWindow()
            return true
        }
        return false
    }

    readonly property bool isCarouselMoving: Math.abs(curCoords.col - overviewContentGroup.carouselCol) > 0.005
                                             || Math.abs(curCoords.row - overviewContentGroup.carouselRow) > 0.005
                                             || container.desktopGesturing
    onIsCarouselMovingChanged: controller.carouselAnimating = isCarouselMoving

    readonly property real appsTransformFactor: !controller.overviewActive
                                              ? container.effectiveAppsShrink
                                              : container.windowStageAppsShift

    transform: [
        Scale {
            origin.x: overviewContentGroup.stageX + overviewContentGroup.stageW / 2
            origin.y: primaryLayer.stageTop
            xScale: 1.0 - (overviewContentGroup.appsTransformFactor * 0.22)
            yScale: 1.0 - (overviewContentGroup.appsTransformFactor * 0.22)
        },
        Translate {
            y: -(overviewContentGroup.appsTransformFactor * Kirigami.Units.gridUnit * 3.5)
        }
    ]

    // GNOME style: the wallpapers of the desktops, below the cards with the windows
    Repeater {
        model: container.wallpaperCards ? desktopModel : null

        delegate: WallpaperCard {
            required property var desktop
            required property int index
            readonly property var cardCoords: overviewContentGroup.container.desktopCoords(index)
            readonly property bool isCurrent: desktop === overviewContentGroup.container.currentDesktop

            container: overviewContentGroup.container
            dx: cardCoords.col - overviewContentGroup.carouselCol
            dy: cardCoords.row - overviewContentGroup.carouselRow
            visible: Math.abs(dx) <= 1.5 && Math.abs(dy) <= 1.5 && Math.abs(dx) + Math.abs(dy) <= 1.6
                     && (isCurrent || overviewContentGroup.container.showAdjacentPeeks || overviewContentGroup.isCarouselMoving)
            cardX: overviewContentGroup.stageX + dx * overviewContentGroup.strideX
            cardY: overviewContentGroup.stageY + dy * overviewContentGroup.strideY
            cardWidth: overviewContentGroup.stageW
            cardHeight: overviewContentGroup.stageH
        }
    }

    // Persistent per-desktop WindowHeap 2D carousel (keeps ExpoLayout slots frozen across switches)
    Repeater {
        model: desktopModel

        delegate: Rectangle {
            id: workspaceCard
            required property var desktop
            required property int index

            readonly property bool isCurrent: desktop === container.currentDesktop
            readonly property var cardCoords: container.desktopCoords(index)
            readonly property real dx: cardCoords.col - overviewContentGroup.carouselCol
            readonly property real dy: cardCoords.row - overviewContentGroup.carouselRow
            readonly property bool usePrimaryLayer: isCurrent && !overviewContentGroup.isCarouselMoving
            readonly property bool isSwitching: Math.abs(overviewContentGroup.curCoords.col - overviewContentGroup.carouselCol) > 0.01
                                                || Math.abs(overviewContentGroup.curCoords.row - overviewContentGroup.carouselRow) > 0.01
                                                || container.desktopGesturing
            readonly property int sideSignX: cardCoords.col < overviewContentGroup.curCoords.col ? 1 : (cardCoords.col > overviewContentGroup.curCoords.col ? -1 : 0)
            readonly property int sideSignY: cardCoords.row < overviewContentGroup.curCoords.row ? 1 : (cardCoords.row > overviewContentGroup.curCoords.row ? -1 : 0)

            // Visible inner peek rectangle clamped to primaryLayer bounds so off-screen
            // card areas never intercept mouse clicks or cross-monitor window drops.
            readonly property real visX: Math.max(0, -x)
            readonly property real visY: Math.max(0, -y)
            readonly property real visW: Math.max(0, Math.min(width, primaryLayer.width - x) - visX)
            readonly property real visH: Math.max(0, Math.min(height, primaryLayer.height - y) - visY)

            property real nudge: (!isCurrent && cardPeekDrop.containsDrag) ? 18 : ((!isCurrent && cardPeekMouse.containsMouse) ? 8 : 0)
            Behavior on nudge { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

            readonly property real peekOpacity: container.opt.AdjacentPeekOpacityPct / 100.0
            property real hoverOpacity: isCurrent ? 1.0 : (cardPeekDrop.containsDrag ? 1.0 : (cardPeekMouse.containsMouse ? Math.max(0.92, peekOpacity) : peekOpacity))
            Behavior on hoverOpacity { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

            readonly property bool isNear: Math.abs(dx) <= 1.5 && Math.abs(dy) <= 1.5 && Math.abs(dx) + Math.abs(dy) <= 1.6
            // Desktops out of sight get their windows once the overview is open, not while it opens
            readonly property bool mayPopulate: isCurrent || isSwitching || (isNear && container.showAdjacentPeeks) || container.ovFactor > 0.999
            property bool populated: false
            onMayPopulateChanged: populated = populated || mayPopulate
            Component.onCompleted: {
                populated = populated || mayPopulate
                if (isCurrent) {
                    overviewContentGroup.currentHeap = cardHeap
                }
            }

            // How far the card still is from its place while the overview opens
            readonly property real entryX: container.wallpaperCards
                                           ? dx * (overviewContentGroup.width - overviewContentGroup.strideX)
                                           : -sideSignX * 140
            readonly property real entryY: container.wallpaperCards
                                           ? dy * (overviewContentGroup.height - overviewContentGroup.strideY)
                                           : -sideSignY * 140

            visible: isCurrent || ((container.showAdjacentPeeks || isSwitching) && isNear && container.ovFactor > 0.001)
            z: isCurrent ? 2 : 1
            width: overviewContentGroup.stageW
            height: overviewContentGroup.stageH
            x: overviewContentGroup.stageX
               + dx * overviewContentGroup.strideX
               + sideSignX * nudge
               + (1.0 - container.ovFactor) * entryX
            y: overviewContentGroup.stageY
               + dy * overviewContentGroup.strideY
               + sideSignY * nudge
               + (1.0 - container.ovFactor) * entryY

            radius: container.plasmaPopupRadius * container.ovFactor
            clip: true
            // Cards with a wallpaper are dimmed by the tint below instead, so that nothing shines through their windows
            opacity: isCurrent ? 1.0 : (container.wallpaperCards ? 1.0 : container.ovFactor * hoverOpacity)
            color: container.wallpaperCards
                   ? "transparent"
                   : (isCurrent
                      ? (container.opt.ShowStageFrame
                         ? Qt.alpha(container.glassSurfaceSubtle, container.glassSurfaceSubtle.a * container.ovFactor)
                         : "transparent")
                      : container.glassSurfaceSubtle)
            border.width: (!isCurrent && cardPeekDrop.containsDrag)
                          ? 2
                          : (((!isCurrent || container.opt.ShowStageFrame) && container.ovFactor > 0.05) ? 1 : 0)
            border.color: (!isCurrent && cardPeekDrop.containsDrag)
                          ? container.accentBorder
                          : ((!isCurrent && cardPeekMouse.containsMouse)
                             ? container.glassBorderHover
                             : (isCurrent
                                ? Qt.alpha(container.glassBorder, container.glassBorder.a * container.ovFactor)
                                : container.glassBorder))

            KWinComponents.WindowFilterModel {
                id: cardWindowsModel
                activity: KWinComponents.Workspace.currentActivity
                desktop: workspaceCard.desktop
                screenName: targetScreen.name
                windowModel: stackModel
                minimizedWindows: container.opt.ShowMinimizedWindows
                windowType: ~KWinComponents.WindowFilterModel.Dock &
                            ~KWinComponents.WindowFilterModel.Desktop &
                            ~KWinComponents.WindowFilterModel.Notification &
                            ~KWinComponents.WindowFilterModel.CriticalNotification
            }

            WindowHeap {
                id: cardHeap
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing * 2
                z: 1
                enabled: workspaceCard.isCurrent && !container.searching && container.windowStageAppsFade > 0.05 && !controller.appsMode
                property var selectedWindow: null
                model: workspaceCard.populated ? cardWindowsModel : null
                organized: true
                animationDuration: (container.ovFactor > 0.99
                                    && !controller.gestureInProgress
                                    && !controller.appsGestureInProgress
                                    && !workspaceCard.isSwitching)
                                   ? container.mainDuration
                                   : 0
                animationEnabled: animationDuration > 0
                padding: container.opt.WindowHeapPadding
                Component.onCompleted: container.limitWindowScale(layout)
                onActivated: {
                    if (workspaceCard.isCurrent) {
                        controller.deactivate()
                    }
                }

                delegate: OverviewWindow {
                    sceneContainer: overviewContentGroup.container
                    windowHeap: cardHeap
                    layout: cardHeap.layout
                    contentItemParent: workspaceCard.usePrimaryLayer ? primaryWindowsLayer : cardClipContainer
                    partialActivationFactor: workspaceCard.isCurrent ? container.ovFactor : 1.0
                    closeButtonVisible: workspaceCard.isCurrent && container.opt.ShowWindowCloseButtons
                    windowTitleVisible: workspaceCard.isCurrent && container.opt.ShowWindowTitles
                }
            }

            Binding {
                target: overviewContentGroup
                property: "dragActive"
                value: cardHeap.dragActive
                when: workspaceCard.isCurrent
            }

            onIsCurrentChanged: {
                cardHeap.resetSelected()
                if (isCurrent) {
                    overviewContentGroup.currentHeap = cardHeap
                }
            }

            // Clipped layer for non-current peek cards and sliding transitions
            Item {
                id: cardClipContainer
                anchors.fill: parent
                z: 2
            }

            // Subtle frosted tint + drag-hover accent glow for adjacent peek cards
            Rectangle {
                anchors.fill: parent
                z: 3
                visible: !workspaceCard.isCurrent
                radius: workspaceCard.radius
                readonly property real dim: container.wallpaperCards ? (1.0 - workspaceCard.hoverOpacity) * container.ovFactor : 0.16
                color: cardPeekDrop.containsDrag ? container.accentTint : Qt.alpha(container.sysBg, dim)
            }

            MouseArea {
                id: cardPeekMouse
                x: workspaceCard.visX
                y: workspaceCard.visY
                width: workspaceCard.visW
                height: workspaceCard.visH
                z: 4
                visible: !workspaceCard.isCurrent
                enabled: !workspaceCard.isCurrent && container.showAdjacentPeeks && workspaceCard.visW > 4 && workspaceCard.visH > 4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (workspaceCard.desktop) {
                        container.setScreenDesktop(workspaceCard.desktop)
                    }
                }
            }

            DropArea {
                id: cardPeekDrop
                x: workspaceCard.visX
                y: workspaceCard.visY
                width: workspaceCard.visW
                height: workspaceCard.visH
                z: 5
                enabled: !workspaceCard.isCurrent && container.showAdjacentPeeks && workspaceCard.visW > 4 && workspaceCard.visH > 4
                keys: ["kwin-window"]
                onEntered: function(drag) {
                    const globalPos = cardPeekDrop.mapToGlobal(drag.x, drag.y)
                    if (KWinComponents.Workspace.screenAt !== undefined
                            && KWinComponents.Workspace.screenAt(globalPos) !== container.targetScreen) {
                        drag.accepted = false
                    }
                }
                onDropped: function(drop) {
                    const globalPos = cardPeekDrop.mapToGlobal(drop.x, drop.y)
                    if (KWinComponents.Workspace.screenAt !== undefined
                            && KWinComponents.Workspace.screenAt(globalPos) !== container.targetScreen) {
                        return
                    }
                    if (drop.source && workspaceCard.desktop) {
                        drop.source.desktops = [workspaceCard.desktop]
                        drop.accept(Qt.MoveAction)
                    }
                }
            }
        }
    }

    // Full-screen layer inside overviewContentGroup for active desktop ExpoCell contentItems
    Item {
        id: primaryWindowsLayer
        anchors.fill: parent
        z: 10
        enabled: !container.searching && container.windowStageAppsFade > 0.05 && !controller.appsMode
    }
}
