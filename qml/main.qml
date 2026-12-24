import QtQuick
import QtQml
import org.kde.kwin as KWinComponents
import org.plasmaplus.private 1.0

KWinComponents.SceneEffect {
    id: effect

    // Expose gesture properties expected by KWin's WindowHeapDelegate.qml.
    readonly property bool gestureInProgress: ctrl.gestureInProgress
    readonly property real partialActivationFactor: ctrl.partialActivationFactor
    property int startRetryCount: 0

    function resetControllerAfterExternalStop() {
        if (ctrl.forceResetState !== undefined) {
            ctrl.forceResetState()
        } else {
            ctrl.deactivate()
        }
    }

    function isLockScreenWindow(win) {
        return Boolean(win && (win.lockScreen === true
                               || win.resourceClass === "kscreenlocker_greet"
                               || win.resourceName === "kscreenlocker_greet"))
    }

    function hasActiveLockScreenWindow() {
        if (KWinComponents.Workspace.screenLocked === true) {
            return true
        }
        const wins = KWinComponents.Workspace.windows || []
        for (let i = 0; i < wins.length; ++i) {
            if (isLockScreenWindow(wins[i])) {
                return true
            }
        }
        return false
    }

    function syncLockScreenState(forceDismiss) {
        const lockedNow = hasActiveLockScreenWindow()
        ctrl.screenLocked = lockedNow
        if (lockedNow || forceDismiss === true) {
            effectStartRetryTimer.stop()
            effect.startRetryCount = 0
            if (effect.visible) {
                effect.visible = false
            }
            if (ctrl.sceneVisible) {
                effect.resetControllerAfterExternalStop()
            }
        }
    }

    function syncEffectVisibility() {
        if (ctrl.sceneVisible) {
            if (ctrl.screenLocked || effect.hasActiveLockScreenWindow()) {
                effect.syncLockScreenState(true)
                return
            }
            if (!effect.visible) {
                effect.visible = true
            }
            if (!effect.visible) {
                if (!effectStartRetryTimer.running) {
                    effect.startRetryCount = 0
                    effectStartRetryTimer.start()
                }
            } else {
                effectStartRetryTimer.stop()
                effect.startRetryCount = 0
            }
        } else {
            effectStartRetryTimer.stop()
            effect.startRetryCount = 0
            if (effect.visible) {
                effect.visible = false
            }
        }
    }

    onVisibleChanged: {
        if (effect.visible) {
            effectStartRetryTimer.stop()
            effect.startRetryCount = 0
            if (!ctrl.sceneVisible) {
                effect.visible = false
            }
        } else {
            if (ctrl.sceneVisible && !effectStartRetryTimer.running) {
                effect.resetControllerAfterExternalStop()
            }
        }
    }

    Component.onCompleted: {
        effect.syncLockScreenState(false)
        effect.syncEffectVisibility()
    }

    Timer {
        id: effectStartRetryTimer
        interval: 45
        repeat: true
        onTriggered: {
            if (!ctrl.sceneVisible || effect.visible) {
                stop()
                effect.startRetryCount = 0
                return
            }
            effect.startRetryCount += 1
            effect.visible = true
            if (effect.visible) {
                stop()
                effect.startRetryCount = 0
                return
            }
            if (effect.startRetryCount >= 6) {
                stop()
                effect.startRetryCount = 0
                effect.resetControllerAfterExternalStop()
            }
        }
    }

    // Repeats a panel click once the scene is closed. Only clicks when that panel really is the
    // window under the pointer, so nothing underneath a hidden panel is ever hit.
    Timer {
        id: panelClickTimer
        interval: 40
        repeat: true
        triggeredOnStart: true
        property var panel: null
        property point pos
        property point cursorBefore
        property int button: 0
        property int attempts: 0

        function begin(window, globalPos, mouseButton) {
            panel = window
            pos = globalPos
            button = mouseButton
            cursorBefore = KWinComponents.Workspace.cursorPos
            attempts = 0
            restart()
        }

        function finish() {
            stop()
            panel = null
        }

        // Auto-hidden panels slide in when the pointer touches the screen edge they belong to
        function touchScreenEdge() {
            const area = panel.output ? panel.output.geometry : null
            if (!area) {
                return
            }
            const right = area.x + area.width - 1
            const bottom = area.y + area.height - 1
            const target = panel.width >= panel.height
                           ? Qt.point(pos.x, panel.y + panel.height / 2 > area.y + area.height / 2 ? bottom : area.y)
                           : Qt.point(panel.x + panel.width / 2 > area.x + area.width / 2 ? right : area.x, pos.y)
            ctrl.movePointer(target)
        }

        onTriggered: {
            attempts += 1
            if (!panel || ctrl.sceneVisible || attempts > 25) {
                finish()
                return
            }
            if (panel.hidden) {
                touchScreenEdge()
                return
            }
            const top = KWinComponents.Workspace.windowAt(pos, 1)
            if (top.length > 0 && top[0] === panel) {
                ctrl.sendPanelClick(pos, button, cursorBefore)
                finish()
            }
        }
    }

    OverviewController {
        id: ctrl

        onSceneVisibleChanged: effect.syncEffectVisibility()
        onPanelClickReady: function(panelWindow, globalPos, button) {
            panelClickTimer.begin(panelWindow, globalPos, button)
        }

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
            if (effect.isLockScreenWindow(win)) {
                effect.syncLockScreenState(true)
                return
            }
            handleWorkspaceWindowEvent(win)
        }

        function onWindowAdded(win) {
            if (effect.isLockScreenWindow(win)) {
                effect.syncLockScreenState(true)
                return
            }
            handleWorkspaceWindowEvent(win)
        }

        function onWindowRemoved(win) {
            if (effect.isLockScreenWindow(win) || ctrl.screenLocked) {
                effect.syncLockScreenState(false)
            }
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

    // Screen edges and corners; the delay and push distance come from KDE's Screen Edges page
    Instantiator {
        model: ["EdgeTop", "EdgeTopRight", "EdgeRight", "EdgeBottomRight",
                "EdgeBottom", "EdgeBottomLeft", "EdgeLeft", "EdgeTopLeft"].map(function(key, index) {
            return { edge: index, action: ctrl.options[key] }
        }).filter(function(e) { return e.action !== 0 })

        delegate: KWinComponents.ScreenEdgeHandler {
            required property var modelData
            edge: modelData.edge
            mode: KWinComponents.ScreenEdgeHandler.Pointer
            onActivated: {
                // Revealing an auto-hidden panel for a click touches the edge as well
                if (!panelClickTimer.running) {
                    ctrl.handleScreenEdge(modelData.action === 2)
                }
            }
        }
    }

    Instantiator {
        model: ctrl.touchEdges

        delegate: KWinComponents.ScreenEdgeHandler {
            required property int modelData
            edge: modelData
            mode: KWinComponents.ScreenEdgeHandler.Touch
            onActivated: ctrl.handleScreenEdge(false)
        }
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

    delegate: OverviewScene {
        controller: ctrl
        targetScreen: KWinComponents.SceneView.screen
        isPrimaryScreen: (KWinComponents.Workspace.screenOrder && KWinComponents.Workspace.screenOrder.length > 0)
                         ? (KWinComponents.Workspace.screenOrder[0] === KWinComponents.SceneView.screen)
                         : (KWinComponents.Workspace.activeScreen === KWinComponents.SceneView.screen)
    }
}
