import QtQuick
import QtQml
import org.kde.kwin as KWinComponents
import org.plasmaplus.private 1.0

KWinComponents.SceneEffect {
    id: effect

    visible: ctrl.sceneVisible

    OverviewController {
        id: ctrl

        hostDesktopCount: (KWinComponents.Workspace.desktops || []).length
        hostDesktopGridWidth: KWinComponents.Workspace.desktopGridWidth || 1
        hostDesktopGridHeight: KWinComponents.Workspace.desktopGridHeight || 1
        hostCurrentDesktopIndex: {
            const list = KWinComponents.Workspace.desktops || []
            const cur = KWinComponents.Workspace.currentDesktop
            for (let i = 0; i < list.length; ++i) {
                if (list[i] === cur) {
                    return i
                }
            }
            return 0
        }
        screenLocked: KWinComponents.Workspace.screenLocked === true

        onRequestSwitchDesktopIndex: function(targetIdx) {
            const list = KWinComponents.Workspace.desktops || []
            if (targetIdx < 0 || targetIdx >= list.length) {
                return
            }
            const targetDesk = list[targetIdx]
            if (!targetDesk) {
                return
            }
            if (KWinComponents.Workspace.setCurrentDesktopForScreen !== undefined) {
                const screens = KWinComponents.Workspace.screens || KWinComponents.Workspace.screenOrder || []
                if (screens.length > 0) {
                    for (let i = 0; i < screens.length; ++i) {
                        KWinComponents.Workspace.setCurrentDesktopForScreen(targetDesk, screens[i])
                    }
                } else {
                    KWinComponents.Workspace.currentDesktop = targetDesk
                }
            } else {
                KWinComponents.Workspace.currentDesktop = targetDesk
            }
        }
    }

    Connections {
        target: KWinComponents.Workspace
        ignoreUnknownSignals: true

        function onCurrentDesktopChanged() {
            ctrl.notifyDesktopChanged()
        }

        function handleWorkspaceWindowEvent(win) {
            if (!ctrl.overviewActive || !win) {
                return
            }
            if (win.dock || win.desktopWindow || win.popupWindow) {
                return
            }
            if (!(win.normalWindow || win.dialog || win.utility)) {
                return
            }
            if (ctrl.onWorkspaceWindowActivated(win.minimized === true)) {
                if (win.minimized) {
                    win.minimized = false
                }
                KWinComponents.Workspace.activeWindow = win
                ctrl.deactivate()
            }
        }

        function onWindowActivated(win) {
            handleWorkspaceWindowEvent(win)
        }

        function onWindowAdded(win) {
            handleWorkspaceWindowEvent(win)
        }
    }

    KWinComponents.ShortcutHandler {
        name: "PlasmaPlusToggle"
        text: "Toggle Plasma Plus Overview"
        sequence: "Meta+W"
        onActivated: ctrl.handleMetaToggle()
    }

    KWinComponents.ShortcutHandler {
        name: "PlasmaPlusApps"
        text: "Toggle Plasma Plus App Grid"
        sequence: "Meta+A"
        onActivated: ctrl.handleAppsShortcut()
    }

    // 8-slot touchpad swipe handlers (3 & 4 fingers x Up, Down, Left, Right)
    Instantiator {
        model: (ctrl.gestureConfigRevision >= 0) ? [
            { fingers: 3, dirCode: OverviewController.DirUp, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Up },
            { fingers: 3, dirCode: OverviewController.DirDown, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Down },
            { fingers: 3, dirCode: OverviewController.DirLeft, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Left },
            { fingers: 3, dirCode: OverviewController.DirRight, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Right },
            { fingers: 4, dirCode: OverviewController.DirUp, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Up },
            { fingers: 4, dirCode: OverviewController.DirDown, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Down },
            { fingers: 4, dirCode: OverviewController.DirLeft, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Left },
            { fingers: 4, dirCode: OverviewController.DirRight, kwinDir: KWinComponents.SwipeGestureHandler.Direction.Right }
        ].filter(function(s) {
            return ctrl.configuredSwipeAction(s.fingers, s.dirCode) !== 0
        }) : []

        delegate: KWinComponents.SwipeGestureHandler {
            required property var modelData
            direction: modelData.kwinDir
            fingerCount: modelData.fingers
            onProgressChanged: ctrl.handleSwipeProgress(modelData.fingers, modelData.dirCode, progress)
            onActivated: ctrl.handleSwipeActivated(modelData.fingers, modelData.dirCode)
            onCancelled: ctrl.handleSwipeCancelled(modelData.fingers, modelData.dirCode)
        }
    }

    delegate: Main {
        controller: ctrl
        targetScreen: KWinComponents.SceneView.screen
        isPrimaryScreen: (KWinComponents.Workspace.screenOrder && KWinComponents.Workspace.screenOrder.length > 0)
                         ? (KWinComponents.Workspace.screenOrder[0] === KWinComponents.SceneView.screen)
                         : (KWinComponents.Workspace.activeScreen === KWinComponents.SceneView.screen)
    }
}
