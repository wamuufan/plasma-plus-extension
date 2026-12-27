import QtQuick
import org.kde.kwin.private.effects

// A window in the overview: KWin's own delegate plus middle click and the right-click menu.
WindowHeapDelegate {
    id: overviewWindow

    required property var sceneContainer
    readonly property var opt: sceneContainer.opt

    onSelectedChanged: {
        if (selected) {
            windowHeap.selectedWindow = window
        }
    }

    // Smooth shrink + translucency while dragging so drop targets stay clearly visible
    targetScale: activeDragHandler.active ? opt.DragWindowScalePct / 100.0 : 1.0
    Behavior on targetScale {
        NumberAnimation {
            duration: sceneContainer.quickDuration
            easing.type: Easing.OutCubic
        }
    }

    Binding {
        target: overviewWindow.contentItem
        property: "opacity"
        value: overviewWindow.opt.DragWindowOpacityPct / 100.0
        when: overviewWindow.activeDragHandler.active
    }

    TapHandler {
        parent: overviewWindow.contentItem
        acceptedButtons: Qt.MiddleButton
        enabled: overviewWindow.opt.WindowMiddleClickAction !== 0
        onTapped: {
            if (overviewWindow.opt.WindowMiddleClickAction === 1) {
                if (overviewWindow.window.closeable) {
                    overviewWindow.window.closeWindow()
                }
            } else if (overviewWindow.window.minimizable) {
                overviewWindow.window.minimized = !overviewWindow.window.minimized
            }
        }
    }

    TapHandler {
        parent: overviewWindow.contentItem
        acceptedButtons: Qt.RightButton
        enabled: overviewWindow.opt.WindowContextMenu
        onTapped: function(eventPoint) {
            const pos = sceneContainer.mapFromItem(null, eventPoint.scenePosition.x, eventPoint.scenePosition.y)
            sceneContainer.openWindowMenu(overviewWindow.window, pos.x, pos.y)
        }
    }
}
