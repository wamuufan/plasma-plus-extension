import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import org.kde.kwin.private.effects

// Everything on screens other than the primary one: the windows of the current desktop.
Item {
    id: secondaryLayer

    // Scene context
    required property var container
    readonly property var controller: container.controller

    WallpaperCard {
        container: secondaryLayer.container
        visible: secondaryLayer.container.wallpaperCards
        cardX: secondaryHeap.x
        cardY: secondaryHeap.y
        cardWidth: secondaryHeap.width
        cardHeight: secondaryHeap.height
    }

    Rectangle {
        visible: container.opt.ShowStageFrame && container.ovFactor > 0.001
        anchors.fill: secondaryHeap
        radius: container.plasmaPopupRadius * container.ovFactor
        color: container.wallpaperCards ? "transparent" : Qt.alpha(container.glassSurfaceSubtle, container.glassSurfaceSubtle.a * container.ovFactor)
        border.width: container.ovFactor > 0.05 ? 1 : 0
        border.color: Qt.alpha(container.glassBorder, container.glassBorder.a * container.ovFactor)
    }

    KWinComponents.WindowFilterModel {
        id: screenWindowsModel
        windowModel: container.stackModel
        desktop: container.currentDesktop
        screenName: container.targetScreen.name
        activity: KWinComponents.Workspace.currentActivity
        minimizedWindows: container.opt.ShowMinimizedWindows
        windowType: ~KWinComponents.WindowFilterModel.Dock &
                    ~KWinComponents.WindowFilterModel.Desktop &
                    ~KWinComponents.WindowFilterModel.Notification &
                    ~KWinComponents.WindowFilterModel.CriticalNotification
    }

    WindowHeap {
        id: secondaryHeap
        property var selectedWindow: null
        anchors.fill: parent
        anchors.topMargin: container.safeTop + Kirigami.Units.largeSpacing
        anchors.bottomMargin: container.safeBottom + Kirigami.Units.largeSpacing
        anchors.leftMargin: container.safeLeft + Kirigami.Units.largeSpacing
        anchors.rightMargin: container.safeRight + Kirigami.Units.largeSpacing
        model: screenWindowsModel
        organized: true
        animationDuration: (container.ovFactor > 0.99 && !controller.gestureInProgress) ? container.mainDuration : 0
        animationEnabled: animationDuration > 0
        padding: container.opt.WindowHeapPadding
        onActivated: controller.deactivate()
        onDragActiveChanged: controller.windowDragActive = dragActive
        Component.onCompleted: container.limitWindowScale(layout)

        delegate: OverviewWindow {
            sceneContainer: secondaryLayer.container
            windowHeap: secondaryHeap
            layout: secondaryHeap.layout
            contentItemParent: secondaryWindowsLayer
            partialActivationFactor: container.ovFactor
            closeButtonVisible: container.opt.ShowWindowCloseButtons
            windowTitleVisible: container.opt.ShowWindowTitles
        }
    }

    Item {
        id: secondaryWindowsLayer
        anchors.fill: parent
    }
}
