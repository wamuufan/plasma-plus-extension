import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import org.kde.kwin.private.effects

FocusScope {
    id: container

    required property QtObject controller
    required property QtObject targetScreen
    required property bool isPrimaryScreen
    readonly property bool isRealPrimaryScreen: (KWinComponents.Workspace.screenOrder && KWinComponents.Workspace.screenOrder.length > 0)
                                                ? (KWinComponents.Workspace.screenOrder[0] === container.targetScreen)
                                                : container.isPrimaryScreen

    // Bind directly to live KDE system color scheme (tracks Breeze Dark/Light + wallpaper accent)
    Kirigami.Theme.inherit: false
    Kirigami.Theme.colorSet: Kirigami.Theme.Window

    readonly property color sysBg: Kirigami.Theme.backgroundColor
    readonly property color sysAltBg: Kirigami.Theme.alternateBackgroundColor
    readonly property color sysText: Kirigami.Theme.textColor
    readonly property color sysSubText: Kirigami.Theme.disabledTextColor
    readonly property color sysAccent: Kirigami.Theme.highlightColor
    readonly property color sysHighlightText: Kirigami.Theme.highlightedTextColor
    readonly property color sysHover: Kirigami.Theme.hoverColor
    readonly property color sysFocus: Kirigami.Theme.focusColor
    readonly property bool isDarkScheme: sysBg.hslLightness < 0.5

    // Derived dynamic frosted-glass palette (zero hardcoded RGB values)
    readonly property color glassSurface: Qt.alpha(sysBg, isDarkScheme ? 0.62 : 0.76)
    readonly property color glassSurfaceStrong: Qt.alpha(sysBg, isDarkScheme ? 0.78 : 0.86)
    readonly property color glassSurfaceSubtle: Qt.alpha(sysAltBg, isDarkScheme ? 0.34 : 0.48)
    readonly property color glassHover: Qt.alpha(sysText, isDarkScheme ? 0.14 : 0.10)
    readonly property color glassPressed: Qt.alpha(sysText, isDarkScheme ? 0.22 : 0.16)
    readonly property color glassBorder: Qt.alpha(sysText, isDarkScheme ? 0.16 : 0.18)
    readonly property color glassBorderHover: Qt.alpha(sysText, isDarkScheme ? 0.30 : 0.28)
    readonly property color accentTint: Qt.alpha(sysAccent, isDarkScheme ? 0.36 : 0.24)
    readonly property color accentBorder: Qt.alpha(sysAccent, 0.88)

    // KDE Plasma / Breeze corner radius tokens
    readonly property real plasmaFrameRadius: Math.max(4, Kirigami.Units.cornerRadius)
    readonly property real plasmaCardRadius: Math.max(6, Kirigami.Units.cornerRadius * 1.5)
    readonly property real plasmaPopupRadius: Math.max(8, Kirigami.Units.cornerRadius * 2)

    // System-derived durations (scales automatically with KDE Animation Speed slider)
    readonly property int mainDuration: Math.max(0, controller.animationDuration)
    readonly property int quickDuration: Math.round(mainDuration * 0.5)
    readonly property int appsDuration: mainDuration

    // Safe screen area respecting user's Plasma panels & dock dynamically
    ExpoArea {
        id: expoArea
        screen: container.targetScreen
    }

    readonly property real safeTop: Math.max(Kirigami.Units.largeSpacing * 2, expoArea.height > 0 ? Math.min(height * 0.25, Math.max(0, expoArea.y)) : 0)
    readonly property real safeBottom: Math.max(Kirigami.Units.largeSpacing * 2, expoArea.height > 0 ? Math.min(height * 0.25, Math.max(0, height - (expoArea.y + expoArea.height))) : 0)
    readonly property real safeLeft: Math.max(Kirigami.Units.largeSpacing * 3, expoArea.width > 0 ? Math.min(width * 0.25, Math.max(0, expoArea.x)) : 0)
    readonly property real safeRight: Math.max(Kirigami.Units.largeSpacing * 3, expoArea.width > 0 ? Math.min(width * 0.25, Math.max(0, width - (expoArea.x + expoArea.width))) : 0)

    function getScreenDesktop() {
        return (KWinComponents.Workspace.currentDesktopForScreen !== undefined)
               ? KWinComponents.Workspace.currentDesktopForScreen(container.targetScreen)
               : KWinComponents.Workspace.currentDesktop
    }

    function setScreenDesktop(desk) {
        if (!desk) {
            return
        }
        if (KWinComponents.Workspace.setCurrentDesktopForScreen !== undefined) {
            KWinComponents.Workspace.setCurrentDesktopForScreen(desk, container.targetScreen)
        } else {
            KWinComponents.Workspace.currentDesktop = desk
        }
    }

    property QtObject currentDesktop: getScreenDesktop()
    readonly property int currentDesktopIndex: {
        const list = KWinComponents.Workspace.desktops || []
        for (let i = 0; i < list.length; ++i) {
            if (list[i] === container.currentDesktop) return i
        }
        return 0
    }
    readonly property bool modelFiltering: controller.appsModel && controller.appsModel.filterText !== undefined
                                           ? (controller.appsModel.filterText.trim().length > 0)
                                           : (controller.searchText.trim().length > 0)
    readonly property bool searching: modelFiltering && controller.searchText.trim().length > 0

    // Fallback-safe system blur properties (supports both live-reloaded QML and newly compiled plugin)
    readonly property bool sysBlurEnabled: controller.blurEnabled === undefined ? true : controller.blurEnabled
    readonly property real sysBlurStrength: controller.blurStrength === undefined ? 0.85 : controller.blurStrength

    // Fallback-safe [Effect-plasmaplus] config properties (compatible with pre-relogin .so)
    readonly property int workspaceOrientation: controller.workspaceOrientation === undefined ? 0 : controller.workspaceOrientation
    readonly property int workspaceLayoutMode: controller.workspaceLayoutMode === undefined ? 0 : controller.workspaceLayoutMode
    readonly property int desktopCount: Math.max(1, (KWinComponents.Workspace.desktops || []).length)
    readonly property int effDesktopCols: {
        if (controller.effectiveDesktopColumns !== undefined) {
            return Math.max(1, controller.effectiveDesktopColumns)
        }
        if (workspaceLayoutMode === 1) {
            return desktopCount
        }
        if (workspaceLayoutMode === 2) {
            return 1
        }
        return Math.max(1, KWinComponents.Workspace.desktopGridWidth || desktopCount)
    }
    readonly property int effDesktopRows: {
        if (controller.effectiveDesktopRows !== undefined) {
            return Math.max(1, controller.effectiveDesktopRows)
        }
        if (workspaceLayoutMode === 1) {
            return 1
        }
        if (workspaceLayoutMode === 2) {
            return desktopCount
        }
        return Math.max(1, KWinComponents.Workspace.desktopGridHeight || 1)
    }
    readonly property bool isVerticalLayout: effDesktopRows > 1 && effDesktopCols === 1
    readonly property bool wrapDesktops: controller.wrapAroundDesktops === true

    function desktopCoords(idx) {
        // Touch grid-related properties so bindings re-evaluate on KWin layout changes
        const cols = Math.max(1, container.effDesktopCols)
        const gridDep = container.effDesktopRows + container.workspaceLayoutMode + container.workspaceOrientation + container.desktopCount
        if (gridDep < 0) {
            return { col: 0, row: 0 }
        }
        if (controller.desktopGridCoordsByIndex !== undefined) {
            const pt = controller.desktopGridCoordsByIndex(idx)
            if (pt && pt.x >= 0 && pt.y >= 0) {
                return { col: pt.x, row: pt.y }
            }
        }
        if (cols === 1) {
            return { col: 0, row: idx }
        }
        return { col: idx % cols, row: Math.floor(idx / cols) }
    }

    readonly property bool showWorkspaceStrip: controller.showWorkspaceStrip === undefined ? true : controller.showWorkspaceStrip
    readonly property int workspaceStripPosition: controller.workspaceStripPosition === undefined ? 0 : controller.workspaceStripPosition
    readonly property int effectiveStripSide: workspaceStripPosition === 0
                                              ? ((effDesktopRows > 1 && effDesktopCols === 1) ? 4 : 1)
                                              : workspaceStripPosition
    readonly property int workspaceStripAlignment: controller.workspaceStripAlignment === undefined ? 0 : controller.workspaceStripAlignment
    readonly property real workspaceStripScale: Math.max(0.60, Math.min(1.50, (controller.workspaceStripScalePct === undefined ? 100 : controller.workspaceStripScalePct) / 100.0))
    readonly property bool showWorkspaceLabels: controller.showWorkspaceLabels === undefined ? true : controller.showWorkspaceLabels
    readonly property bool showWorkspaceStripInApps: controller.showWorkspaceStripInApps === undefined ? true : controller.showWorkspaceStripInApps

    readonly property bool showAdjacentPeeks: controller.showAdjacentPeeks === undefined ? true : controller.showAdjacentPeeks
    readonly property real adjacentPeekFraction: Math.max(0.03, Math.min(0.18, (controller.adjacentPeekSizePct === undefined ? 8 : controller.adjacentPeekSizePct) / 100.0))
    readonly property bool overviewWheelSwitchDesktop: controller.overviewWheelSwitchDesktop === undefined ? true : controller.overviewWheelSwitchDesktop
    readonly property bool invertOverviewWheel: controller.invertOverviewWheel === true

    readonly property int searchBarPosition: controller.searchBarPosition === undefined ? 0 : controller.searchBarPosition
    readonly property int searchBarAlignment: controller.searchBarAlignment === undefined ? 0 : controller.searchBarAlignment
    readonly property real searchBarWidthFraction: Math.max(0.25, Math.min(0.80, (controller.searchBarWidthPct === undefined ? 42 : controller.searchBarWidthPct) / 100.0))

    readonly property bool showWindowTitles: controller.showWindowTitles === undefined ? true : controller.showWindowTitles
    readonly property bool showWindowCloseButtons: controller.showWindowCloseButtons === undefined ? true : controller.showWindowCloseButtons
    readonly property bool showStageFrame: controller.showStageFrame === undefined ? true : controller.showStageFrame
    readonly property int windowHeapPaddingPx: Math.max(0, controller.windowHeapPadding === undefined ? 12 : controller.windowHeapPadding)
    readonly property int backdropClickAction: controller.backdropClickAction === undefined ? 0 : controller.backdropClickAction

    readonly property int systemPanelsMode: controller.systemPanelsMode === undefined ? 0 : controller.systemPanelsMode
    readonly property int gridCols: Math.max(4, controller.appGridColumns === undefined ? 6 : controller.appGridColumns)
    readonly property int gridRows: Math.max(3, controller.appGridRows === undefined ? 4 : controller.appGridRows)
    readonly property int appGridOrientation: controller.appGridOrientation === undefined ? 0 : controller.appGridOrientation
    readonly property bool isVerticalAppGrid: appGridOrientation === 1
    readonly property int appGridScrollAxis: controller.appGridScrollAxis === undefined ? 0 : controller.appGridScrollAxis
    readonly property bool useVerticalAppGridScroll: appGridScrollAxis === 2 || (appGridScrollAxis === 0 && isVerticalAppGrid)
    readonly property int appGridHAlignment: controller.appGridHAlignment === undefined ? 0 : controller.appGridHAlignment
    readonly property int appGridVAlignment: controller.appGridVAlignment === undefined ? 0 : controller.appGridVAlignment
    readonly property real appGridWidthFraction: Math.max(0.50, Math.min(1.00, (controller.appGridWidthPct === undefined ? 88 : controller.appGridWidthPct) / 100.0))
    readonly property real appGridHeightFraction: Math.max(0.50, Math.min(1.00, (controller.appGridHeightPct === undefined ? 86 : controller.appGridHeightPct) / 100.0))
    readonly property real appGridIconScale: Math.max(0.65, Math.min(1.40, (controller.appGridIconScalePct === undefined ? 100 : controller.appGridIconScalePct) / 100.0))
    readonly property bool showAppLabels: controller.showAppLabels === undefined ? true : controller.showAppLabels
    readonly property int pageDotsPosition: controller.pageDotsPosition === undefined ? 0 : controller.pageDotsPosition
    readonly property int folderPopupPosition: controller.folderPopupPosition === undefined ? 0 : controller.folderPopupPosition
    readonly property int folderCols: Math.max(2, Math.min(6, controller.folderColumns === undefined ? 3 : controller.folderColumns))
    readonly property int folderRows: Math.max(2, Math.min(6, controller.folderRows === undefined ? 3 : controller.folderRows))
    readonly property int folderViewMode: controller.folderViewMode === undefined ? 0 : controller.folderViewMode
    readonly property bool appGridFreePlacement: controller.appGridFreePlacement === undefined ? true : controller.appGridFreePlacement
    readonly property int folderMode: controller.folderMode === undefined ? 0 : controller.folderMode
    readonly property bool showSortPageContextMenu: controller.showSortPageContextMenu === undefined ? true : controller.showSortPageContextMenu
    readonly property bool dragFolderMergeEnabled: folderMode === 0
    readonly property bool foldersEnabled: folderMode !== 2
    readonly property bool desktopGesturing: controller.desktopGestureInProgress === true
    readonly property real desktopGestureDelta: controller.desktopGestureOffset === undefined ? 0.0 : controller.desktopGestureOffset
    property real overviewWheelAccum: 0

    Timer {
        id: overviewWheelCooldown
        interval: 220
        repeat: false
    }

    Timer {
        id: overviewWheelResetTimer
        interval: 160
        repeat: false
        onTriggered: container.overviewWheelAccum = 0
    }

    function handleBackdropClicked() {
        if (container.backdropClickAction === 0) {
            controller.deactivate()
        } else if (container.backdropClickAction === 1) {
            if (container.searching) {
                controller.searchText = ""
                container.forceActiveFocus()
            } else if (appGridStage.openFolderId !== "") {
                appGridStage.commitFolderTitle()
                appGridStage.openFolderId = ""
            } else if (controller.appsMode) {
                controller.closeAppsMode()
            } else {
                controller.deactivate()
            }
        }
    }

    function handleOverviewDesktopWheel(wheel) {
        if (!container.isRealPrimaryScreen || !container.overviewWheelSwitchDesktop || controller.appsMode || container.appsProgress >= 0.05 || container.searching) {
            return
        }
        if (overviewWheelCooldown.running) {
            wheel.accepted = true
            return
        }
        const dx = wheel.angleDelta.x !== 0 ? wheel.angleDelta.x : wheel.pixelDelta.x
        const dy = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.pixelDelta.y
        const delta = Math.abs(dx) >= Math.abs(dy) ? dx : dy
        if (delta === 0) {
            return
        }
        container.overviewWheelAccum += delta
        overviewWheelResetTimer.restart()

        if (Math.abs(container.overviewWheelAccum) >= 35) {
            const list = KWinComponents.Workspace.desktops || []
            const invertSign = container.invertOverviewWheel ? -1 : 1
            const step = (container.overviewWheelAccum < 0 ? 1 : -1) * invertSign
            let nextIdx = container.currentDesktopIndex + step
            container.overviewWheelAccum = 0
            overviewWheelCooldown.restart()
            if (list.length > 0) {
                if (container.wrapDesktops) {
                    nextIdx = ((nextIdx % list.length) + list.length) % list.length
                }
                if (nextIdx >= 0 && nextIdx < list.length) {
                    container.setScreenDesktop(list[nextIdx])
                }
            }
        }
        wheel.accepted = true
    }

    // Smooth single-scene Overview opening/closing progress (0 = desktop, 1 = Overview)
    property real ovFactor: controller.gestureInProgress
                            ? controller.partialActivationFactor
                            : ((controller.overviewActive === undefined || controller.overviewActive) ? 1.0 : 0.0)
    Behavior on ovFactor {
        enabled: container.mainDuration > 0
        NumberAnimation {
            duration: controller.gestureInProgress ? 16 : container.mainDuration
            easing.type: controller.gestureInProgress ? Easing.Linear : Easing.OutCubic
        }
    }

    // Smooth single-scene transition factor: 0.0 = Overview, 1.0 = App Grid
    // Tracks 3-finger swipe in real time when appsGestureInProgress is true!
    property real appsProgress: (controller.appsGestureInProgress === true)
                                ? controller.appsFactor
                                : (controller.appsMode ? 1.0 : 0.0)
    Behavior on appsProgress {
        enabled: container.appsDuration > 0
        NumberAnimation {
            duration: (controller.appsGestureInProgress === true) ? 16 : container.appsDuration
            easing.type: (controller.appsGestureInProgress === true) ? Easing.Linear : Easing.OutCubic
        }
    }
    readonly property real effectiveAppsShrink: container.appsProgress * container.ovFactor
    // Phase 1 (0.0 -> 0.38): Windows fade out completely and gently lift/scale before App Grid icons arrive.
    readonly property real windowStageAppsFade: Math.max(0.0, 1.0 - Math.min(1.0, container.effectiveAppsShrink / 0.38))
    // Smooth ease-out curve for window scale/translation so windows don't snap or jitter near vanish point.
    readonly property real windowStageAppsShift: {
        const t = Math.min(1.0, container.effectiveAppsShrink / 0.45)
        return 1.0 - Math.pow(1.0 - t, 2)
    }
    // Phase 2 (0.28 -> 1.0): App Grid fades and rises in only as windows are nearly/fully gone.
    readonly property real appGridReveal: {
        const raw = Math.max(0.0, Math.min(1.0, (container.effectiveAppsShrink - 0.28) / 0.72))
        return raw * raw * (3.0 - 2.0 * raw) // smoothstep for jitter-free entry/exit
    }

    // Fast exit multiplier when closing Overview/App Grid so floating chrome/search vanishes BEFORE windows land
    readonly property real exitFastFade: (controller.overviewActive || controller.gestureInProgress)
                                         ? container.ovFactor
                                         : Math.max(0.0, (container.ovFactor - 0.35) / 0.65)
    property real searchReveal: (container.searchBarPosition !== 3 && container.searching) ? 1.0 : 0.0
    Behavior on searchReveal {
        enabled: container.quickDuration > 0 && (controller.overviewActive === true)
        NumberAnimation {
            duration: container.quickDuration
            easing.type: Easing.OutCubic
        }
    }

    focus: true

    Component.onCompleted: {
        if (controller.overviewActive && container.isRealPrimaryScreen) {
            container.forceActiveFocus()
        }
    }

    Connections {
        target: controller
        function onOverviewActiveChanged() {
            if (controller.overviewActive && container.isRealPrimaryScreen) {
                container.forceActiveFocus()
            }
        }
    }

    Connections {
        target: KWinComponents.Workspace
        ignoreUnknownSignals: true
        function onCurrentDesktopChanged(previous, current, screen) {
            if (screen === undefined || screen === container.targetScreen) {
                container.currentDesktop = container.getScreenDesktop()
            }
        }
    }

    Keys.onShortcutOverride: function(event) {
        if (!isRealPrimaryScreen) {
            return
        }
        if (event.key === Qt.Key_Escape) {
            event.accepted = true
        } else if ((event.modifiers & Qt.MetaModifier)
                   && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
                   && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            event.accepted = true
        }
    }

    // Type anywhere in Overview or App Grid to immediately search applications
    Keys.onPressed: function(event) {
        if (!isRealPrimaryScreen) return
        if ((event.modifiers & Qt.MetaModifier)
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
                && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            if (controller.handleMetaNumberKey(event.key - Qt.Key_0)) {
                event.accepted = true
                return
            }
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (searching && controller.appsModel.count > 0) {
                controller.launchApp(searchResultsList.currentIndex >= 0 ? searchResultsList.currentIndex : 0)
                event.accepted = true
            }
        } else if (event.key === Qt.Key_Escape && appGridStage.contextMenuOpen) {
            appGridStage.closeContextMenu()
            event.accepted = true
        } else if (event.key === Qt.Key_Escape && appGridStage.openFolderId !== "") {
            appGridStage.commitFolderTitle()
            appGridStage.openFolderId = ""
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            if (controller.handleEscapeKey()) {
                event.accepted = true
            }
        } else if (event.key === Qt.Key_Down && searching) {
            searchResultsList.currentIndex = Math.min(controller.appsModel.count - 1, searchResultsList.currentIndex + 1)
            event.accepted = true
        } else if (event.key === Qt.Key_Up && searching) {
            searchResultsList.currentIndex = Math.max(0, searchResultsList.currentIndex - 1)
            event.accepted = true
        } else if (!searching && controller.appsMode && appGridStage.openFolderId === "" && !folderTitleInput.activeFocus
                   && (event.key === Qt.Key_Right || (container.isVerticalAppGrid && event.key === Qt.Key_Down))) {
            if (appPages.currentIndex < appGridStage.pageCount - 1) {
                appPages.currentIndex += 1
            }
            event.accepted = true
        } else if (!searching && controller.appsMode && appGridStage.openFolderId === "" && !folderTitleInput.activeFocus
                   && (event.key === Qt.Key_Left || (container.isVerticalAppGrid && event.key === Qt.Key_Up))) {
            if (appPages.currentIndex > 0) {
                appPages.currentIndex -= 1
            }
            event.accepted = true
        } else if (container.searchBarPosition !== 3 && event.key === Qt.Key_Backspace && searchInput.text.length > 0 && !searchInput.activeFocus) {
            searchInput.text = searchInput.text.slice(0, -1)
            searchInput.forceActiveFocus()
            event.accepted = true
        } else if (container.searchBarPosition !== 3 && event.text.length > 0 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                   && event.key !== Qt.Key_Escape && event.key !== Qt.Key_Tab && !searchInput.activeFocus) {
            searchInput.forceActiveFocus()
            searchInput.text += event.text
            event.accepted = true
        }
    }

    KWinComponents.WindowModel {
        id: stackModel
    }

    KWinComponents.VirtualDesktopModel {
        id: desktopModel
    }

    // 1. Live Desktop Wallpaper + Real-Time GPU Frosted Glass Blur (honors KWin Blur settings!)
    Item {
        id: wallpaperSource
        anchors.fill: parent
        visible: false
        readonly property real screenScale: (container.targetScreen && container.targetScreen.scale !== undefined && container.targetScreen.scale > 0)
                                            ? container.targetScreen.scale
                                            : Screen.devicePixelRatio

        layer.enabled: true
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: Qt.size(Math.max(1, Math.round(width * screenScale)),
                                   Math.max(1, Math.round(height * screenScale)))

        Repeater {
            model: KWinComponents.WindowFilterModel {
                activity: KWinComponents.Workspace.currentActivity
                desktop: container.currentDesktop
                screenName: targetScreen.name
                windowModel: stackModel
                windowType: KWinComponents.WindowFilterModel.Desktop
            }
            KWinComponents.WindowThumbnail {
                wId: model.window.internalId
                anchors.fill: parent
                smooth: true
            }
        }
    }

    MultiEffect {
        anchors.fill: parent
        source: wallpaperSource
        autoPaddingEnabled: false
        blurEnabled: container.sysBlurEnabled
        blurMax: 48
        blur: container.sysBlurStrength * container.ovFactor
        brightness: (container.isDarkScheme ? -0.14 : 0.06) * container.ovFactor
        saturation: 0.08 * container.ovFactor
    }

    // Flat, uniform system-palette ambient glass scrim (avoids 8-bit gradient banding)
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(container.sysBg, (container.isDarkScheme ? 0.30 : 0.24) * container.ovFactor)
    }

    // Click empty backdrop according to configured BackdropClickAction
    MouseArea {
        anchors.fill: parent
        onClicked: container.handleBackdropClicked()
        onWheel: function(wheel) { container.handleOverviewDesktopWheel(wheel) }
    }

    Connections {
        target: overviewContentGroup
        enabled: container.isRealPrimaryScreen
        function onDragActiveChanged() {
            if (controller.windowDragActive !== undefined) {
                controller.windowDragActive = overviewContentGroup.dragActive
            }
        }
    }

    Connections {
        target: secondaryHeap
        enabled: !container.isRealPrimaryScreen
        function onDragActiveChanged() {
            if (controller.windowDragActive !== undefined) {
                controller.windowDragActive = secondaryHeap.dragActive
            }
        }
    }

    // Render visible Plasma panel popups, tooltips, and context menus on all screens
    Item {
        id: systemPopupsLayer
        anchors.fill: parent
        z: 85
        visible: container.systemPanelsMode !== 3 && container.ovFactor > 0.01

        Repeater {
            model: KWinComponents.WindowFilterModel {
                windowModel: stackModel
                screenName: targetScreen.name
                minimizedWindows: true
                windowType: KWinComponents.WindowFilterModel.AppletPopup |
                            KWinComponents.WindowFilterModel.PopupMenu |
                            KWinComponents.WindowFilterModel.DropdownMenu |
                            KWinComponents.WindowFilterModel.Tooltip |
                            KWinComponents.WindowFilterModel.Dialog |
                            KWinComponents.WindowFilterModel.Utility |
                            KWinComponents.WindowFilterModel.Normal
            }

            KWinComponents.WindowThumbnail {
                property bool cachedPopupWindow: false
                function refreshPopupFlag() {
                    cachedPopupWindow = Boolean(model.window && model.window.popupWindow === true)
                }
                Component.onCompleted: refreshPopupFlag()
                onWIdChanged: refreshPopupFlag()

                readonly property bool isPlasmaShell: model.window.resourceClass === "plasmashell"
                                                      || model.window.resourceName === "plasmashell"
                readonly property bool isPlasmaPopup: !model.window.hidden
                                                      && !model.window.minimized
                                                      && !model.window.dock
                                                      && !model.window.desktopWindow
                                                      && model.window.width > 0
                                                      && model.window.height > 0
                                                      && (cachedPopupWindow
                                                          || model.window.appletPopup === true
                                                          || model.window.tooltip === true
                                                          || model.window.dropdownMenu === true
                                                          || model.window.popupMenu === true
                                                          || (isPlasmaShell
                                                              && (model.window.skipTaskbar === true
                                                                  || model.window.skipSwitcher === true
                                                                  || model.window.dialog === true)))
                visible: isPlasmaPopup
                z: model.window.stackingOrder
                wId: model.window.internalId
                x: model.window.x - targetScreen.geometry.x
                y: model.window.y - targetScreen.geometry.y
                width: model.window.width
                height: model.window.height
                opacity: container.ovFactor

                MouseArea {
                    anchors.fill: parent
                    enabled: parent.visible
                    acceptedButtons: Qt.AllButtons
                    onPressed: function(mouse) { mouse.accepted = true }
                    onClicked: function(mouse) { mouse.accepted = true }
                }
            }
        }
    }

    // Filter real KWin windows to this monitor + current desktop
    KWinComponents.WindowFilterModel {
        id: screenWindowsModel
        windowModel: stackModel
        desktop: container.currentDesktop
        screenName: targetScreen.name
        activity: KWinComponents.Workspace.currentActivity
        minimizedWindows: true
        windowType: ~KWinComponents.WindowFilterModel.Dock &
                    ~KWinComponents.WindowFilterModel.Desktop &
                    ~KWinComponents.WindowFilterModel.Notification &
                    ~KWinComponents.WindowFilterModel.CriticalNotification
    }

    // =========================================================================
    // CROSS-SCREEN DRAG PREVIEW & KWIN 6 SCREEN TRANSFER HANDLER
    // =========================================================================
    Item {
        id: crossScreenDragPreview
        z: 90
        property Item draggedItem: null
        property bool activePreview: false
        readonly property var draggedWindow: (draggedItem && draggedItem.Drag) ? draggedItem.Drag.source : null

        width: draggedItem ? draggedItem.width * draggedItem.scale : 0
        height: draggedItem ? draggedItem.height * draggedItem.scale : 0
        opacity: 0.82
        visible: activePreview
                 && draggedItem !== null
                 && draggedItem.Drag !== undefined
                 && draggedItem.Drag.active
                 && draggedWindow !== null

        Loader {
            anchors.fill: parent
            active: crossScreenDragPreview.visible
            sourceComponent: KWinComponents.WindowThumbnail {
                anchors.fill: parent
                wId: crossScreenDragPreview.draggedWindow.internalId
            }
        }
    }

    Connections {
        target: effect
        ignoreUnknownSignals: true

        function onItemDraggedOutOfScreen(item, screens) {
            if (!item || !item.Drag || !item.Drag.source || !item.Drag.active || !screens || screens.length === 0) {
                crossScreenDragPreview.activePreview = false
                crossScreenDragPreview.draggedItem = null
                return
            }

            const win = item.Drag.source
            if (win.output === container.targetScreen) {
                crossScreenDragPreview.activePreview = false
                crossScreenDragPreview.draggedItem = null
                return
            }

            let found = false
            for (let i = 0; i < screens.length; ++i) {
                if (screens[i] === container.targetScreen) {
                    found = true
                    break
                }
            }

            if (!found) {
                crossScreenDragPreview.activePreview = false
                crossScreenDragPreview.draggedItem = null
                return
            }

            const globalTopLeft = item.mapToGlobal(0, 0)
            const localTopLeft = container.mapFromGlobal(globalTopLeft.x, globalTopLeft.y)
            crossScreenDragPreview.draggedItem = item
            crossScreenDragPreview.x = localTopLeft.x
            crossScreenDragPreview.y = localTopLeft.y
            crossScreenDragPreview.activePreview = true
        }

        function onItemDroppedOutOfScreen(pos, item, screen) {
            crossScreenDragPreview.activePreview = false
            crossScreenDragPreview.draggedItem = null

            if (!item || !item.Drag || !item.Drag.source) {
                return
            }

            const win = item.Drag.source
            const destScreen = (KWinComponents.Workspace.screenAt !== undefined
                                ? KWinComponents.Workspace.screenAt(pos)
                                : null) || screen
            if (!destScreen || destScreen !== container.targetScreen || win.output === destScreen) {
                return
            }

            KWinComponents.Workspace.sendClientToScreen(win, destScreen)
            if (container.isRealPrimaryScreen && container.currentDesktop) {
                win.desktops = [container.currentDesktop]
            } else if (win.desktops && win.desktops.length > 0 && container.currentDesktop
                       && win.desktops.indexOf(container.currentDesktop) === -1) {
                win.desktops = [container.currentDesktop]
            }
        }
    }

    // =========================================================================
    // SECONDARY MONITOR LAYOUT: Blurred wallpaper + real GPU WindowHeap only
    // =========================================================================
    Rectangle {
        id: secondaryStageFrame
        visible: container.showStageFrame && !container.isRealPrimaryScreen && container.ovFactor > 0.001
        anchors.fill: parent
        anchors.topMargin: container.safeTop + Kirigami.Units.largeSpacing
        anchors.bottomMargin: container.safeBottom + Kirigami.Units.largeSpacing
        anchors.leftMargin: container.safeLeft + Kirigami.Units.largeSpacing
        anchors.rightMargin: container.safeRight + Kirigami.Units.largeSpacing
        z: 9
        radius: container.plasmaPopupRadius * container.ovFactor
        color: Qt.alpha(container.glassSurfaceSubtle, container.glassSurfaceSubtle.a * container.ovFactor)
        border.width: container.ovFactor > 0.05 ? 1 : 0
        border.color: Qt.alpha(container.glassBorder, container.glassBorder.a * container.ovFactor)
    }

    Item {
        id: secondaryWindowsLayer
        anchors.fill: parent
        visible: !container.isRealPrimaryScreen
        z: 11
    }

    WindowHeap {
        id: secondaryHeap
        visible: !container.isRealPrimaryScreen
        anchors.fill: parent
        anchors.topMargin: container.safeTop + Kirigami.Units.largeSpacing
        anchors.bottomMargin: container.safeBottom + Kirigami.Units.largeSpacing
        anchors.leftMargin: container.safeLeft + Kirigami.Units.largeSpacing
        anchors.rightMargin: container.safeRight + Kirigami.Units.largeSpacing
        z: 10
        model: screenWindowsModel
        organized: true
        animationDuration: (container.ovFactor > 0.99 && !controller.gestureInProgress) ? container.mainDuration : 0
        animationEnabled: container.ovFactor > 0.99 && !controller.gestureInProgress && container.mainDuration > 0
        padding: container.windowHeapPaddingPx
        onActivated: controller.deactivate()

        delegate: WindowHeapDelegate {
            windowHeap: secondaryHeap
            layout: secondaryHeap.layout
            contentItemParent: secondaryWindowsLayer
            partialActivationFactor: container.ovFactor
            closeButtonVisible: container.showWindowCloseButtons
            windowTitleVisible: container.showWindowTitles
        }
    }

    // =========================================================================
    // PRIMARY MONITOR LAYOUT: Unified Single-Scene Plasma Plus Overview + App Grid
    // =========================================================================
    Item {
        id: primaryLayer
        anchors.fill: parent
        visible: container.isRealPrimaryScreen

        MouseArea {
            anchors.fill: parent
            z: 100
            acceptedButtons: Qt.NoButton
            enabled: container.overviewWheelSwitchDesktop && !controller.appsMode && container.appsProgress < 0.05 && !container.searching
            onWheel: function(wheel) { container.handleOverviewDesktopWheel(wheel) }
        }

        readonly property real smallGap: Kirigami.Units.smallSpacing
        readonly property real largeGap: Kirigami.Units.largeSpacing
        readonly property real searchHeight: Math.max(38, Math.round(Kirigami.Units.gridUnit * 2.35))
        readonly property real baseBottom: (container.systemPanelsMode === 0 || container.systemPanelsMode === 2)
                                           ? Math.max(container.safeBottom, Kirigami.Units.gridUnit * 4.2)
                                           : container.safeBottom

        readonly property bool searchAtTop: container.searchBarPosition === 0
                                            || (container.searchBarPosition === 2 && (container.searching || container.searchReveal > 0.005))
        readonly property bool searchAtBottom: container.searchBarPosition === 1

        readonly property real searchTopY: container.safeTop + smallGap
        readonly property real searchBottomY: primaryLayer.height - baseBottom - smallGap - searchHeight
        readonly property real searchY: searchAtBottom ? searchBottomY : searchTopY

        readonly property bool stripVisibleInOverview: container.showWorkspaceStrip
        readonly property bool stripVisibleInApps: container.showWorkspaceStrip && container.showWorkspaceStripInApps
        readonly property bool stripVisibleForSearch: container.showWorkspaceStrip
                                                      && (container.showWorkspaceStripInApps || container.appsProgress < 0.5)

        readonly property real stripLeftReserved: (stripVisibleInOverview && container.effectiveStripSide === 3)
                                                  ? (workspaceStrip.width + largeGap * 2)
                                                  : 0
        readonly property real stripRightReserved: (stripVisibleInOverview && container.effectiveStripSide === 4)
                                                   ? (workspaceStrip.width + largeGap * 2)
                                                   : 0
        readonly property real stripTopReserved: (stripVisibleInOverview && container.effectiveStripSide === 1)
                                                 ? (workspaceStrip.height + largeGap)
                                                 : 0
        readonly property real stripBottomReserved: (stripVisibleInOverview && container.effectiveStripSide === 2)
                                                    ? (workspaceStrip.height + largeGap)
                                                    : 0

        readonly property real peekPadX: (container.showAdjacentPeeks && container.effDesktopCols > 1)
                                         ? Math.round(primaryLayer.width * container.adjacentPeekFraction)
                                         : 0
        readonly property real peekPadY: (container.showAdjacentPeeks && container.effDesktopRows > 1)
                                         ? Math.round(primaryLayer.height * container.adjacentPeekFraction)
                                         : 0

        readonly property real stageTop: container.safeTop + smallGap
                                         + (searchAtTop ? (searchHeight + largeGap) : 0)
                                         + stripTopReserved
                                         + (peekPadY > 0 ? peekPadY : smallGap)
        readonly property real stageBottom: baseBottom + largeGap
                                            + (searchAtBottom ? (searchHeight + largeGap) : 0)
                                            + stripBottomReserved
                                            + (peekPadY > 0 ? peekPadY : smallGap)
        readonly property real stageLeft: container.safeLeft + largeGap + stripLeftReserved
                                          + Math.max(largeGap, peekPadX)
        readonly property real stageRight: container.safeRight + largeGap + stripRightReserved
                                           + Math.max(largeGap, peekPadX)

        readonly property real appsStageTop: container.safeTop + smallGap
                                             + (container.searchBarPosition === 0 ? (searchHeight + largeGap) : 0)
                                             + ((stripVisibleInApps && container.effectiveStripSide === 1) ? (workspaceStrip.appsTargetH + largeGap) : 0)
                                             + smallGap
        readonly property real appsStageBottom: baseBottom + largeGap
                                                + (container.searchBarPosition === 1 ? (searchHeight + largeGap) : 0)
                                                + ((stripVisibleInApps && container.effectiveStripSide === 2) ? (workspaceStrip.appsTargetH + largeGap) : 0)
        readonly property real appsStageLeft: container.safeLeft + largeGap * 2
                                              + ((stripVisibleInApps && container.effectiveStripSide === 3) ? (workspaceStrip.appsTargetW + largeGap * 2) : 0)
        readonly property real appsStageRight: container.safeRight + largeGap * 2
                                               + ((stripVisibleInApps && container.effectiveStripSide === 4) ? (workspaceStrip.appsTargetW + largeGap * 2) : 0)

        readonly property real searchLeftReserved: container.safeLeft + largeGap
                                                   + ((stripVisibleForSearch && container.effectiveStripSide === 3) ? (workspaceStrip.width + largeGap) : 0)
        readonly property real searchRightReserved: container.safeRight + largeGap
                                                    + ((stripVisibleForSearch && container.effectiveStripSide === 4) ? (workspaceStrip.width + largeGap) : 0)
        readonly property real searchAvailW: Math.max(Kirigami.Units.gridUnit * 14, primaryLayer.width - searchLeftReserved - searchRightReserved)

        // A. Frosted Pill Search Bar (Top, Bottom, HiddenUntilTyping, or Disabled)
        Rectangle {
            id: searchPill
            x: container.searchBarAlignment === 1
               ? primaryLayer.searchLeftReserved
               : (container.searchBarAlignment === 2
                  ? (primaryLayer.width - primaryLayer.searchRightReserved - width)
                  : (primaryLayer.searchLeftReserved + Math.round((primaryLayer.searchAvailW - width) / 2)))
            y: primaryLayer.searchY
               + ((1.0 - container.ovFactor) * (primaryLayer.searchAtBottom ? Kirigami.Units.gridUnit * 2 : -Kirigami.Units.gridUnit * 2))
            width: Math.min(primaryLayer.searchAvailW, Math.max(Kirigami.Units.gridUnit * 14, Math.round(primaryLayer.searchAvailW * container.searchBarWidthFraction)))
            height: primaryLayer.searchHeight
            radius: container.plasmaFrameRadius
            z: 20
            opacity: container.searchBarPosition === 3
                     ? 0.0
                     : (container.searchBarPosition === 2
                        ? (container.searchReveal * container.exitFastFade)
                        : container.exitFastFade)
            visible: container.searchBarPosition !== 3 && opacity > 0.005
            color: searchInput.activeFocus || searchInput.text.length > 0
                   ? container.glassSurfaceStrong
                   : container.glassSurface
            border.width: 1
            border.color: searchInput.activeFocus
                          ? container.sysFocus
                          : container.glassBorder

            Behavior on color { ColorAnimation { duration: container.quickDuration } }
            Behavior on border.color { ColorAnimation { duration: container.quickDuration } }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.largeSpacing * 1.5
                anchors.rightMargin: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing * 2

                Kirigami.Icon {
                    source: "search"
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    isMask: true
                    color: searchInput.activeFocus ? container.sysText : container.sysSubText
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        text: "Type to search"
                        font: Kirigami.Theme.defaultFont
                        color: container.sysSubText
                        visible: searchInput.text.length === 0
                    }

                    TextInput {
                        id: searchInput
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.right: parent.right
                        font: Kirigami.Theme.defaultFont
                        color: container.sysText
                        selectionColor: container.sysAccent
                        selectedTextColor: container.sysHighlightText
                        clip: true
                        text: controller.searchText
                        onTextEdited: {
                            controller.searchText = text
                            searchResultsList.currentIndex = 0
                        }
                        Keys.onReturnPressed: {
                            if (controller.appsModel.count > 0) {
                                controller.launchApp(searchResultsList.currentIndex >= 0 ? searchResultsList.currentIndex : 0)
                            }
                        }
                        Keys.onEnterPressed: {
                            if (controller.appsModel.count > 0) {
                                controller.launchApp(searchResultsList.currentIndex >= 0 ? searchResultsList.currentIndex : 0)
                            }
                        }
                        Keys.onDownPressed: {
                            searchResultsList.currentIndex = Math.min(controller.appsModel.count - 1, searchResultsList.currentIndex + 1)
                        }
                        Keys.onUpPressed: {
                            searchResultsList.currentIndex = Math.max(0, searchResultsList.currentIndex - 1)
                        }
                    }
                }

                Rectangle {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                    radius: container.plasmaFrameRadius
                    visible: searchInput.text.length > 0
                    color: clearMouse.containsMouse ? container.glassHover : "transparent"

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.small
                        height: Kirigami.Units.iconSizes.small
                        source: "edit-clear-symbolic"
                        isMask: true
                        color: container.sysText
                    }

                    MouseArea {
                        id: clearMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: controller.searchText = ""
                    }
                }
            }
        }

        // B. Virtual Workspaces Strip (True 2D Rows x Columns on Top/Bottom/Left/Right)
        Item {
            id: workspaceStrip
            readonly property int cols: container.effDesktopCols
            readonly property int rows: container.effDesktopRows
            readonly property bool isSideRail: container.effectiveStripSide === 3 || container.effectiveStripSide === 4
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
                                  : (wsMouse.containsMouse ? container.glassBorderHover : container.glassBorder)
                    scale: wsDrop.containsDrag ? 1.12 : (wsMouse.pressed ? 0.96 : (wsMouse.containsMouse ? 1.05 : 1.0))

                    Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

                    // Live mini desktop + live windows scaled directly to thumbnail size (panel-gap free)
                    Item {
                        id: miniCanvas
                        anchors.fill: parent
                        anchors.margins: 2
                        clip: true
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

                    Rectangle {
                        anchors.fill: parent
                        color: wsDrop.containsDrag
                               ? container.accentTint
                               : Qt.alpha(container.sysBg, wsThumb.isCurrent ? 0.08 : 0.28)
                    }

                    // Workspace label pill
                    Rectangle {
                        id: wsLblPill
                        visible: container.showWorkspaceLabels
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Kirigami.Units.smallSpacing
                        width: Math.min(parent.width - Kirigami.Units.largeSpacing, wsLbl.implicitWidth + Kirigami.Units.largeSpacing * 1.5)
                        height: wsLbl.implicitHeight + Kirigami.Units.smallSpacing
                        radius: container.plasmaFrameRadius
                        color: container.glassSurfaceStrong

                        Text {
                            id: wsLbl
                            anchors.centerIn: parent
                            text: wsThumb.desktop.name || ("Workspace " + (wsThumb.index + 1))
                            font.family: Kirigami.Theme.smallFont.family
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            font.bold: wsThumb.isCurrent
                            color: container.sysText
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: wsMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            container.setScreenDesktop(wsThumb.desktop)
                            if (controller.appsMode) {
                                controller.closeAppsMode()
                            }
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

        // C. Unified Overview Group (both persistent desktop WindowHeaps AND primaryWindowsLayer
        // share this exact parent transform so ExpoCell::mapRectToItem cancels the transform
        // completely (T^-1 * T = I) and windows NEVER get stuck shrunk when returning from App Grid!)
        Item {
            id: overviewContentGroup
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

            readonly property real sidePeekGap: Kirigami.Units.largeSpacing * 2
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
                         && container.mainDuration > 0
                NumberAnimation {
                    duration: container.mainDuration
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on carouselRow {
                enabled: overviewContentGroup.carouselInitialized
                         && !container.desktopGesturing
                         && container.mainDuration > 0
                NumberAnimation {
                    duration: container.mainDuration
                    easing.type: Easing.OutCubic
                }
            }
            Component.onCompleted: carouselInitialized = true

            readonly property bool isCarouselMoving: Math.abs(curCoords.col - overviewContentGroup.carouselCol) > 0.005
                                                     || Math.abs(curCoords.row - overviewContentGroup.carouselRow) > 0.005
                                                     || container.desktopGesturing
            onIsCarouselMovingChanged: {
                if (container.isRealPrimaryScreen && controller.carouselAnimating !== undefined) {
                    controller.carouselAnimating = isCarouselMoving
                }
            }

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

                    property real hoverOpacity: isCurrent ? 1.0 : (cardPeekDrop.containsDrag ? 1.0 : (cardPeekMouse.containsMouse ? 0.92 : 0.72))
                    Behavior on hoverOpacity { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }

                    visible: (isCurrent || ((container.showAdjacentPeeks || isSwitching)
                                            && Math.abs(dx) <= 1.5
                                            && Math.abs(dy) <= 1.5
                                            && (Math.abs(dx) + Math.abs(dy) <= 1.6)))
                             && (isCurrent || container.ovFactor > 0.001)
                    z: isCurrent ? 2 : 1
                    width: overviewContentGroup.stageW
                    height: overviewContentGroup.stageH
                    x: overviewContentGroup.stageX
                       + dx * overviewContentGroup.strideX
                       + sideSignX * nudge
                       - sideSignX * (1.0 - container.ovFactor) * 140
                    y: overviewContentGroup.stageY
                       + dy * overviewContentGroup.strideY
                       + sideSignY * nudge
                       - sideSignY * (1.0 - container.ovFactor) * 140

                    radius: container.plasmaPopupRadius * container.ovFactor
                    clip: true
                    opacity: isCurrent ? 1.0 : container.ovFactor * hoverOpacity
                    color: isCurrent
                           ? (container.showStageFrame
                              ? Qt.alpha(container.glassSurfaceSubtle, container.glassSurfaceSubtle.a * container.ovFactor)
                              : "transparent")
                           : container.glassSurfaceSubtle
                    border.width: (!isCurrent && cardPeekDrop.containsDrag)
                                  ? 2
                                  : (((!isCurrent || container.showStageFrame) && container.ovFactor > 0.05) ? 1 : 0)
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
                        minimizedWindows: true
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
                        model: cardWindowsModel
                        organized: true
                        animationDuration: (container.ovFactor > 0.99
                                            && !controller.gestureInProgress
                                            && !(controller.appsGestureInProgress === true)
                                            && !workspaceCard.isSwitching)
                                           ? container.mainDuration
                                           : 0
                        animationEnabled: animationDuration > 0
                        padding: container.windowHeapPaddingPx
                        onActivated: {
                            if (workspaceCard.isCurrent) {
                                controller.deactivate()
                            }
                        }

                        delegate: WindowHeapDelegate {
                            id: cardThumb
                            windowHeap: cardHeap
                            layout: cardHeap.layout
                            contentItemParent: workspaceCard.usePrimaryLayer ? primaryWindowsLayer : cardClipContainer
                            partialActivationFactor: workspaceCard.isCurrent ? container.ovFactor : 1.0
                            closeButtonVisible: workspaceCard.isCurrent && container.showWindowCloseButtons
                            windowTitleVisible: workspaceCard.isCurrent && container.showWindowTitles

                            // Smooth shrink + translucency while dragging so drop targets stay clearly visible
                            targetScale: activeDragHandler.active ? 0.42 : 1.0
                            Behavior on targetScale {
                                NumberAnimation {
                                    duration: container.quickDuration
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Binding {
                                target: cardThumb.contentItem
                                property: "opacity"
                                value: 0.72
                                when: cardThumb.activeDragHandler.active
                            }
                        }
                    }

                    Binding {
                        target: overviewContentGroup
                        property: "dragActive"
                        value: cardHeap.dragActive
                        when: workspaceCard.isCurrent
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
                        color: cardPeekDrop.containsDrag ? container.accentTint : Qt.alpha(container.sysBg, 0.16)
                        Behavior on color { ColorAnimation { duration: container.quickDuration } }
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

        // D. Paginated App Grid (surges smoothly UP inside the exact same GPU scene!)
        Item {
            id: appGridStage
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.topMargin: primaryLayer.appsStageTop
            anchors.bottomMargin: primaryLayer.appsStageBottom
            anchors.leftMargin: primaryLayer.appsStageLeft
            anchors.rightMargin: primaryLayer.appsStageRight
            z: 12

            readonly property int effectiveDotsPos: container.pageDotsPosition === 0
                                                    ? (container.isVerticalAppGrid ? 4 : 1)
                                                    : container.pageDotsPosition
            property real openFolderOriginX: width / 2
            property real openFolderOriginY: height / 2

            readonly property bool hasFolderApi: controller.appsModel.pageCount !== undefined
            readonly property bool isFreePlacement: hasFolderApi && container.appGridFreePlacement && (controller.appsModel.freePlacement === undefined ? true : controller.appsModel.freePlacement)
            readonly property int layoutRev: hasFolderApi ? controller.appsModel.layoutRevision : 0
            readonly property int itemsPerPage: container.gridCols * container.gridRows
            readonly property int basePageCount: hasFolderApi
                                                 ? (layoutRev >= 0 ? controller.appsModel.pageCount : 1)
                                                 : Math.max(1, Math.ceil(controller.appsModel.count / itemsPerPage))
            readonly property int pageCount: (draggingGridPage >= 0 && hasFolderApi) ? (basePageCount + 1) : basePageCount
            onPageCountChanged: {
                appPages.syncPagesModel()
            }

            property string openFolderId: ""
            property bool pendingFocusFolderTitle: false
            readonly property bool effectFolderOpen: controller.folderOpen === true
            onEffectFolderOpenChanged: {
                if (!effectFolderOpen && openFolderId !== "") {
                    commitFolderTitle()
                    openFolderId = ""
                }
            }
            readonly property bool closeFolderTrigger: !controller.appsMode || container.searching || (controller.overviewActive === false) || !container.foldersEnabled
            onCloseFolderTriggerChanged: {
                if (closeFolderTrigger) {
                    closeContextMenu()
                    if (openFolderId !== "") {
                        commitFolderTitle()
                        openFolderId = ""
                    }
                }
            }
            onOpenFolderIdChanged: {
                if (controller.folderOpen !== undefined) {
                    controller.folderOpen = (openFolderId !== "")
                }
                if (openFolderId !== "") {
                    closeContextMenu()
                } else {
                    pendingFocusFolderTitle = false
                    folderDragIndex = -1
                    folderDragOutside = false
                    folderDragApp = ({})
                    folderHoveredIndex = -1
                    folderHoveredRemoveBtn = false
                    folderEdgeDir = 0
                    folderEdgePageTimer.stop()
                    folderPagesList.currentIndex = 0
                    if (!container.searching) {
                        container.forceActiveFocus()
                    }
                }
            }
            readonly property var openFolderApps: (openFolderId !== "" && hasFolderApi && layoutRev >= 0)
                                                  ? controller.appsModel.getFolderApps(openFolderId)
                                                  : []
            onOpenFolderAppsChanged: {
                if (openFolderId !== "" && openFolderApps.length === 0) {
                    openFolderId = ""
                }
            }
            readonly property string openFolderName: {
                if (openFolderId === "" || !hasFolderApi) {
                    return ""
                }
                const rev = layoutRev
                if (rev < 0) {
                    return "Folder"
                }
                const pCount = controller.appsModel.pageCount
                for (let p = 0; p < pCount; ++p) {
                    const n = controller.appsModel.pageItemCount(p)
                    for (let s = 0; s < n; ++s) {
                        const item = controller.appsModel.getPageItem(p, s)
                        if (item && item.isFolder && item.id === openFolderId) {
                            return item.name || "Folder"
                        }
                    }
                }
                return "Folder"
            }

            function commitFolderTitle() {
                if (openFolderId !== "" && hasFolderApi) {
                    const t = folderTitleInput.text.trim()
                    if (t.length > 0 && t !== openFolderName) {
                        controller.appsModel.renameFolder(openFolderId, t)
                    }
                }
            }

            // App Grid right-click context menu state
            property bool contextMenuOpen: false
            property real contextMenuX: 0
            property real contextMenuY: 0
            property int contextMenuPage: -1
            property int contextMenuSlot: -1
            property var contextMenuTarget: ({})
            property var contextMenuItems: []

            function closeContextMenu() {
                contextMenuOpen = false
                contextMenuItems = []
            }

            function openContextMenuAt(stageX, stageY, hit) {
                if (draggingGridPage >= 0 || container.searching || openFolderId !== "") {
                    return
                }
                const items = []
                let targetEntry = ({})
                const targetPage = hit ? hit.page : appPages.currentIndex
                const occupied = Boolean(hit && hit.inBounds && hit.occupied)
                if (occupied) {
                    targetEntry = itemAtPageSlot(hit.page, hit.slot)
                    if (targetEntry.isFolder === true) {
                        if (container.foldersEnabled) {
                            items.push({ action: "openFolder", label: "Open folder", icon: "document-open" })
                            items.push({ action: "renameFolder", label: "Rename folder", icon: "edit-rename" })
                        }
                        items.push({ action: "dissolveFolder", label: "Ungroup folder", icon: "edit-delete-remove" })
                    } else if (container.foldersEnabled && hasFolderApi) {
                        items.push({ action: "createFolder", label: "Create folder", icon: "folder-new" })
                        const folders = controller.appsModel.listFolders ? controller.appsModel.listFolders() : []
                        for (let i = 0; i < folders.length; ++i) {
                            const f = folders[i]
                            if (f && f.id) {
                                items.push({
                                    action: "addToFolder",
                                    folderId: f.id,
                                    label: "Add to \"" + (f.name || "Folder") + "\"",
                                    icon: "folder"
                                })
                            }
                        }
                    }
                }
                if (container.showSortPageContextMenu && hasFolderApi) {
                    if (items.length > 0) {
                        items.push({ isSeparator: true })
                    }
                    items.push({ action: "sortPage", label: "Sort this page (A–Z)", icon: "view-sort-ascending" })
                }
                if (items.length === 0) {
                    closeContextMenu()
                    return
                }
                contextMenuPage = targetPage
                contextMenuSlot = occupied ? hit.slot : -1
                contextMenuTarget = occupied ? targetEntry : ({})
                contextMenuItems = items
                contextMenuX = stageX
                contextMenuY = stageY
                contextMenuOpen = true
            }

            function focusFolderTitleAfterOpen() {
                if (folderPopupOverlay.visible) {
                    pendingFocusFolderTitle = false
                    Qt.callLater(function() {
                        folderTitleInput.forceActiveFocus()
                        folderTitleInput.selectAll()
                    })
                } else {
                    pendingFocusFolderTitle = true
                }
            }

            function executeContextMenuAction(item) {
                if (!item || !hasFolderApi) {
                    closeContextMenu()
                    return
                }
                const p = contextMenuPage
                const s = contextMenuSlot
                const target = contextMenuTarget
                const action = item.action || ""
                closeContextMenu()

                if (action === "createFolder") {
                    if (p >= 0 && s >= 0 && controller.appsModel.createFolderWithApp) {
                        const fid = controller.appsModel.createFolderWithApp(p, s, "Folder")
                        if (fid && fid !== "") {
                            const g = gridGeometry()
                            const col = s % g.cols
                            const row = Math.floor(s / g.cols)
                            openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                            openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                            openFolderId = fid
                            focusFolderTitleAfterOpen()
                        }
                    }
                } else if (action === "addToFolder") {
                    if (p >= 0 && s >= 0 && item.folderId && controller.appsModel.addAppToFolder) {
                        controller.appsModel.addAppToFolder(p, s, item.folderId)
                    }
                } else if (action === "openFolder") {
                    if (target && target.id) {
                        const g = gridGeometry()
                        const col = s >= 0 ? (s % g.cols) : 0
                        const row = s >= 0 ? Math.floor(s / g.cols) : 0
                        openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                        openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                        openFolderId = target.id || ""
                    }
                } else if (action === "renameFolder") {
                    if (target && target.id) {
                        const g = gridGeometry()
                        const col = s >= 0 ? (s % g.cols) : 0
                        const row = s >= 0 ? Math.floor(s / g.cols) : 0
                        openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                        openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                        openFolderId = target.id || ""
                        focusFolderTitleAfterOpen()
                    }
                } else if (action === "dissolveFolder") {
                    if (target && target.id && controller.appsModel.dissolveFolder) {
                        controller.appsModel.dissolveFolder(target.id || "")
                    }
                } else if (action === "sortPage") {
                    if (p >= 0 && controller.appsModel.sortPage) {
                        controller.appsModel.sortPage(p)
                    }
                }
            }

            // Grid hover + live-swap drag-and-drop state
            property int hoveredGridPage: -1
            property int hoveredGridSlot: -1
            property int draggingGridPage: -1
            property int draggingGridSlot: -1
            property var draggingItemData: ({})
            property real dragX: 0
            property real dragY: 0
            property int hoverGridPage: -1
            property int hoverGridSlot: -1
            property bool hoverIsMerge: false
            property int pendingEdgeDir: 0

            // Folder popup hover + live-swap drag-and-drop state
            property int folderHoveredIndex: -1
            property bool folderHoveredRemoveBtn: false
            property int folderDragIndex: -1
            property var folderDragApp: ({})
            property real folderDragX: 0
            property real folderDragY: 0
            property bool folderDragOutside: false
            property int folderEdgeDir: 0
            property real folderWheelAccum: 0

            Timer {
                id: swapCooldownTimer
                interval: 75
                repeat: false
            }

            Timer {
                id: reorderDwellTimer
                interval: 140
                repeat: false
                property int pendingSwapPage: -1
                property int pendingSwapSlot: -1
                onTriggered: {
                    if (!appGridStage.isFreePlacement
                            && appGridStage.hasFolderApi
                            && appGridStage.draggingGridPage >= 0
                            && !appGridStage.hoverIsMerge
                            && pendingSwapPage >= 0
                            && pendingSwapSlot >= 0
                            && (pendingSwapPage !== appGridStage.draggingGridPage || pendingSwapSlot !== appGridStage.draggingGridSlot)
                            && !swapCooldownTimer.running) {
                        const res = controller.appsModel.movePageItem(appGridStage.draggingGridPage, appGridStage.draggingGridSlot, pendingSwapPage, pendingSwapSlot)
                        if (res && res.page !== undefined) {
                            appGridStage.draggingGridPage = res.page
                            appGridStage.draggingGridSlot = res.slot
                            swapCooldownTimer.restart()
                        }
                    }
                }
            }

            function resetReorderDwell() {
                reorderDwellTimer.stop()
                reorderDwellTimer.pendingSwapPage = -1
                reorderDwellTimer.pendingSwapSlot = -1
            }

            function gridGeometryFor(availW, availH) {
                const cols = container.gridCols
                const rows = container.gridRows
                const gridW = Math.max(cols * 48, Math.floor(availW * container.appGridWidthFraction))
                const gridH = Math.max(rows * 48, Math.floor(availH * container.appGridHeightFraction))
                const cellW = Math.max(1, Math.floor(gridW / cols))
                const cellH = Math.max(1, Math.floor(gridH / rows))
                const actualW = cellW * cols
                const actualH = cellH * rows
                let gridX = (availW - actualW) / 2
                if (container.appGridHAlignment === 1) {
                    gridX = 0
                } else if (container.appGridHAlignment === 2) {
                    gridX = availW - actualW
                }
                let gridY = (availH - actualH) / 2
                if (container.appGridVAlignment === 1) {
                    gridY = 0
                } else if (container.appGridVAlignment === 2) {
                    gridY = availH - actualH
                }
                return { cols: cols, rows: rows, cellW: cellW, cellH: cellH, actualW: actualW, actualH: actualH, gridX: gridX, gridY: gridY }
            }

            function gridGeometry() {
                return gridGeometryFor(appPages.width, appPages.height)
            }

            function itemCountOnPage(p) {
                if (hasFolderApi) {
                    return layoutRev >= 0 ? controller.appsModel.pageItemCount(p) : 0
                }
                return Math.max(0, Math.min(itemsPerPage, controller.appsModel.count - p * itemsPerPage))
            }

            function itemAtPageSlot(p, s) {
                if (hasFolderApi) {
                    return (layoutRev >= 0 ? controller.appsModel.getPageItem(p, s) : ({})) || ({})
                }
                return controller.appsModel.get(p * itemsPerPage + s) || ({})
            }

            function gridSlotAtLocal(mx, my) {
                const g = gridGeometry()
                const lx = mx - g.gridX
                const ly = my - g.gridY
                const col = Math.floor(lx / g.cellW)
                const row = Math.floor(ly / g.cellH)
                const curPage = appPages.currentIndex
                const countOnPage = itemCountOnPage(curPage)
                if (col < 0 || col >= g.cols || row < 0 || row >= g.rows) {
                    return { page: curPage, slot: -1, rawSlot: -1, inBounds: false, occupied: false, countOnPage: countOnPage, normX: 0.5, normY: 0.5 }
                }
                const localIdx = row * g.cols + col
                const normX = (lx - col * g.cellW) / g.cellW
                const normY = (ly - row * g.cellH) / g.cellH
                if (isFreePlacement) {
                    const entry = itemAtPageSlot(curPage, localIdx)
                    const occupied = Boolean(entry && entry.isEmpty !== true && (entry.isFolder === true || (entry.id !== undefined && entry.id !== "")))
                    return {
                        page: curPage,
                        slot: occupied ? localIdx : -1,
                        rawSlot: localIdx,
                        inBounds: true,
                        occupied: occupied,
                        countOnPage: countOnPage,
                        normX: normX,
                        normY: normY,
                    }
                }
                const occupied = localIdx < countOnPage
                return {
                    page: curPage,
                    slot: occupied ? localIdx : -1,
                    rawSlot: localIdx,
                    inBounds: true,
                    occupied: occupied,
                    countOnPage: countOnPage,
                    normX: normX,
                    normY: normY,
                }
            }

            function startGridDrag(page, slot, itemData, px, py) {
                closeContextMenu()
                resetReorderDwell()
                const startPage = (page >= 0) ? page : Math.max(0, appPages.currentIndex)
                draggingGridPage = page
                draggingGridSlot = slot
                draggingItemData = itemData || ({})
                if (appPages.currentIndex !== startPage && startPage < appPagesModel.count) {
                    appPages.currentIndex = startPage
                }
                updateGridDrag(px, py)
            }

            function updateGridDrag(px, py) {
                dragX = px
                dragY = py

                const hit = gridSlotAtLocal(px - appPages.x, py - appPages.y)
                const curPage = hit.page
                if (isFreePlacement) {
                    resetReorderDwell()
                    if (hit.inBounds) {
                        if (hit.occupied && hit.slot >= 0) {
                            const targetSlot = hit.slot
                            const isSelf = (curPage === draggingGridPage && targetSlot === draggingGridSlot)
                            if (isSelf) {
                                hoverGridPage = -1
                                hoverGridSlot = -1
                                hoverIsMerge = false
                            } else if (!draggingItemData.isFolder && container.dragFolderMergeEnabled) {
                                hoverGridPage = curPage
                                hoverGridSlot = targetSlot
                                hoverIsMerge = true
                            } else {
                                hoverGridPage = curPage
                                hoverGridSlot = targetSlot
                                hoverIsMerge = false
                            }
                        } else if (hit.rawSlot >= 0) {
                            hoverGridPage = curPage
                            hoverGridSlot = hit.rawSlot
                            hoverIsMerge = false
                        } else {
                            hoverGridPage = -1
                            hoverGridSlot = -1
                            hoverIsMerge = false
                        }
                    } else {
                        hoverGridPage = -1
                        hoverGridSlot = -1
                        hoverIsMerge = false
                    }
                } else {
                    if (hit.inBounds) {
                        if (hit.slot >= 0) {
                            const targetSlot = hit.slot
                            const isSelf = (curPage === draggingGridPage && targetSlot === draggingGridSlot)
                            if (isSelf) {
                                resetReorderDwell()
                                hoverIsMerge = false
                                hoverGridPage = -1
                                hoverGridSlot = -1
                            } else if (!draggingItemData.isFolder && container.dragFolderMergeEnabled) {
                                const inCenterBox = (hit.normX >= 0.18 && hit.normX <= 0.82 && hit.normY >= 0.18 && hit.normY <= 0.82)
                                if (inCenterBox) {
                                    resetReorderDwell()
                                    hoverGridPage = curPage
                                    hoverGridSlot = targetSlot
                                    hoverIsMerge = true
                                } else {
                                    hoverIsMerge = false
                                    hoverGridPage = curPage
                                    hoverGridSlot = targetSlot
                                    if (reorderDwellTimer.pendingSwapPage !== curPage || reorderDwellTimer.pendingSwapSlot !== targetSlot) {
                                        reorderDwellTimer.pendingSwapPage = curPage
                                        reorderDwellTimer.pendingSwapSlot = targetSlot
                                        reorderDwellTimer.restart()
                                    }
                                }
                            } else {
                                resetReorderDwell()
                                hoverIsMerge = false
                                hoverGridPage = curPage
                                hoverGridSlot = targetSlot
                                if (!swapCooldownTimer.running) {
                                    const res = controller.appsModel.movePageItem(draggingGridPage, draggingGridSlot, curPage, targetSlot)
                                    if (res && res.page !== undefined) {
                                        draggingGridPage = res.page
                                        draggingGridSlot = res.slot
                                        swapCooldownTimer.restart()
                                    }
                                }
                            }
                        } else {
                            resetReorderDwell()
                            hoverIsMerge = false
                            const destSlot = (curPage === draggingGridPage) ? Math.max(0, hit.countOnPage - 1) : hit.countOnPage
                            hoverGridPage = curPage
                            hoverGridSlot = destSlot
                            if ((curPage !== draggingGridPage || destSlot !== draggingGridSlot) && !swapCooldownTimer.running) {
                                const res = controller.appsModel.movePageItem(draggingGridPage, draggingGridSlot, curPage, destSlot)
                                if (res && res.page !== undefined) {
                                    draggingGridPage = res.page
                                    draggingGridSlot = res.slot
                                    appPages.currentIndex = res.page
                                    swapCooldownTimer.restart()
                                }
                            }
                        }
                    } else {
                        resetReorderDwell()
                        hoverGridPage = -1
                        hoverGridSlot = -1
                        hoverIsMerge = false
                    }
                }

                const edgeMargin = Kirigami.Units.gridUnit * 3
                let edgeDir = 0
                if (!container.isVerticalAppGrid) {
                    if (px <= edgeMargin && appPages.currentIndex > 0) {
                        edgeDir = -1
                    } else if (px >= appGridStage.width - edgeMargin && appPages.currentIndex < pageCount - 1) {
                        edgeDir = 1
                    }
                } else {
                    if (py <= edgeMargin && appPages.currentIndex > 0) {
                        edgeDir = -1
                    } else if (py >= appGridStage.height - edgeMargin && appPages.currentIndex < pageCount - 1) {
                        edgeDir = 1
                    }
                }
                pendingEdgeDir = edgeDir
                if (edgeDir !== 0) {
                    if (!edgePageTimer.running) {
                        edgePageTimer.start()
                    }
                } else {
                    edgePageTimer.stop()
                }
            }

            function finishGridDrag() {
                edgePageTimer.stop()
                resetReorderDwell()
                const srcP = draggingGridPage
                const srcS = draggingGridSlot
                const dstP = hoverGridPage
                const dstS = hoverGridSlot
                const doMerge = hoverIsMerge
                const dropPage = Math.max(0, appPages.currentIndex)
                const preDropBaseCount = basePageCount

                if (!hasFolderApi || srcP < 0 || srcS < 0) {
                    draggingGridPage = -1
                    draggingGridSlot = -1
                    hoverGridPage = -1
                    hoverGridSlot = -1
                    hoverIsMerge = false
                    draggingItemData = ({})
                    pendingEdgeDir = 0
                    return
                }

                let desiredPage = dropPage

                if (doMerge && container.dragFolderMergeEnabled && dstP >= 0 && dstS >= 0 && (srcP !== dstP || srcS !== dstS)) {
                    controller.appsModel.dropOntoPageItem(srcP, srcS, dstP, dstS)
                    const postCount = Math.max(1, controller.appsModel.pageCount)
                    const removedPages = preDropBaseCount - postCount
                    let mergedPage = dstP
                    if (removedPages > 0 && srcP < dstP) {
                        mergedPage = Math.max(0, dstP - removedPages)
                    }
                    desiredPage = Math.min(mergedPage, postCount - 1)
                } else if (isFreePlacement) {
                    if (dstP >= 0 && dstS >= 0 && (srcP !== dstP || srcS !== dstS)) {
                        const res = controller.appsModel.movePageItem(srcP, srcS, dstP, dstS)
                        if (res && res.page !== undefined) {
                            desiredPage = res.page
                        }
                    } else if (dropPage !== srcP && dropPage >= preDropBaseCount) {
                        const res = controller.appsModel.movePageItem(srcP, srcS, dropPage, 0)
                        if (res && res.page !== undefined) {
                            desiredPage = res.page
                        }
                    } else {
                        controller.appsModel.compactEmptyPages()
                    }
                } else {
                    if (dropPage !== srcP && dropPage >= preDropBaseCount) {
                        const res = controller.appsModel.movePageItem(srcP, srcS, dropPage, itemCountOnPage(dropPage))
                        if (res && res.page !== undefined) {
                            desiredPage = res.page
                        }
                    }
                    controller.appsModel.compactEmptyPages()
                }

                draggingGridPage = -1
                draggingGridSlot = -1
                hoverGridPage = -1
                hoverGridSlot = -1
                hoverIsMerge = false
                draggingItemData = ({})
                pendingEdgeDir = 0

                const finalPageCount = Math.max(1, controller.appsModel.pageCount)
                const clampedTarget = Math.max(0, Math.min(desiredPage, finalPageCount - 1))
                if (appPages.currentIndex !== clampedTarget) {
                    appPages.currentIndex = clampedTarget
                }
            }

            function cancelGridDrag() {
                edgePageTimer.stop()
                resetReorderDwell()
                const keepPage = Math.max(0, appPages.currentIndex)
                draggingGridPage = -1
                draggingGridSlot = -1
                hoverGridPage = -1
                hoverGridSlot = -1
                hoverIsMerge = false
                draggingItemData = ({})
                pendingEdgeDir = 0
                if (hasFolderApi) {
                    controller.appsModel.compactEmptyPages()
                }
                const clamped = Math.min(keepPage, Math.max(0, basePageCount - 1))
                if (appPages.currentIndex !== clamped) {
                    appPages.currentIndex = clamped
                }
            }

            function folderHitAt(mx, my) {
                if (container.folderViewMode === 0) {
                    const gridX = (folderPagesList.width - folderPopup.folderCols * folderPopup.cellW) / 2
                    const gridY = (folderPagesList.height - folderPopup.folderRows * folderPopup.cellH) / 2
                    const col = Math.floor((mx - gridX) / folderPopup.cellW)
                    const row = Math.floor((my - gridY) / folderPopup.cellH)
                    if (col < 0 || col >= folderPopup.folderCols || row < 0 || row >= folderPopup.folderRows) {
                        return null
                    }
                    const idx = folderPagesList.currentIndex * folderPopup.itemsPerFolderPage + row * folderPopup.folderCols + col
                    if (idx < 0 || idx >= openFolderApps.length) {
                        return null
                    }
                    return { idx: idx, cellX: gridX + col * folderPopup.cellW, cellY: gridY + row * folderPopup.cellH }
                }
                const gridX = (folderScrollView.width - folderPopup.folderCols * folderPopup.cellW) / 2
                const ly = my + folderScrollView.contentY
                const col = Math.floor((mx - gridX) / folderPopup.cellW)
                const row = Math.floor(ly / folderPopup.cellH)
                if (col < 0 || col >= folderPopup.folderCols || row < 0) {
                    return null
                }
                const idx = row * folderPopup.folderCols + col
                if (idx < 0 || idx >= openFolderApps.length) {
                    return null
                }
                return { idx: idx, cellX: gridX + col * folderPopup.cellW, cellY: row * folderPopup.cellH - folderScrollView.contentY }
            }

            function isInsideFolderRemoveCorner(hit, mx, my) {
                if (!hit) {
                    return false
                }
                const btnSize = Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2
                return mx >= hit.cellX + folderPopup.cellW - btnSize
                       && mx <= hit.cellX + folderPopup.cellW
                       && my >= hit.cellY
                       && my <= hit.cellY + btnSize
            }

            function startFolderDrag(index, appData, stageX, stageY, localX, localY) {
                folderDragIndex = index
                folderDragApp = appData || ({})
                updateFolderDrag(stageX, stageY, localX, localY)
            }

            function updateFolderDrag(stageX, stageY, localX, localY) {
                folderDragX = stageX
                folderDragY = stageY

                const inPopup = (stageX >= folderPopup.x && stageX <= folderPopup.x + folderPopup.width
                                 && stageY >= folderPopup.y && stageY <= folderPopup.y + folderPopup.height)
                folderDragOutside = !inPopup
                if (!inPopup) {
                    folderEdgeDir = 0
                    folderEdgePageTimer.stop()
                    return
                }

                if (container.folderViewMode === 0 && folderPopup.folderPageCount > 1) {
                    const edgeMargin = Kirigami.Units.gridUnit * 2.2
                    let eDir = 0
                    if (!container.isVerticalAppGrid) {
                        if (localX <= edgeMargin && folderPagesList.currentIndex > 0) {
                            eDir = -1
                        } else if (localX >= folderPointerArea.width - edgeMargin && folderPagesList.currentIndex < folderPopup.folderPageCount - 1) {
                            eDir = 1
                        }
                    } else {
                        if (localY <= edgeMargin && folderPagesList.currentIndex > 0) {
                            eDir = -1
                        } else if (localY >= folderPointerArea.height - edgeMargin && folderPagesList.currentIndex < folderPopup.folderPageCount - 1) {
                            eDir = 1
                        }
                    }
                    folderEdgeDir = eDir
                    if (eDir !== 0) {
                        if (!folderEdgePageTimer.running) {
                            folderEdgePageTimer.start()
                        }
                    } else {
                        folderEdgePageTimer.stop()
                    }
                } else {
                    folderEdgeDir = 0
                    folderEdgePageTimer.stop()
                }

                const hit = folderHitAt(localX, localY)
                if (hit && hit.idx !== folderDragIndex && !swapCooldownTimer.running && hasFolderApi && openFolderId !== "") {
                    controller.appsModel.moveFolderApp(openFolderId, folderDragIndex, hit.idx)
                    folderDragIndex = hit.idx
                    swapCooldownTimer.restart()
                }
            }

            function finishFolderDrag() {
                folderEdgePageTimer.stop()
                folderEdgeDir = 0
                const src = folderDragIndex
                const outside = folderDragOutside
                const appId = folderDragApp.id || ""
                const fid = openFolderId

                folderDragIndex = -1
                folderDragOutside = false
                folderDragApp = ({})

                if (!hasFolderApi || fid === "" || src < 0) {
                    return
                }
                if (outside && appId !== "") {
                    controller.appsModel.removeAppFromFolder(fid, appId, appPages.currentIndex)
                }
            }

            function cancelFolderDrag() {
                folderEdgePageTimer.stop()
                folderEdgeDir = 0
                folderDragIndex = -1
                folderDragOutside = false
                folderDragApp = ({})
            }

            function handleFolderWheel(event) {
                event.accepted = true
                if (folderWheelCooldown.running || container.folderViewMode !== 0 || folderPopup.folderPageCount <= 1) {
                    return
                }
                const dx = event.angleDelta.x !== 0 ? event.angleDelta.x : event.pixelDelta.x
                const dy = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
                const isDiscreteVerticalWheel = (event.pixelDelta.x === 0
                                                 && event.pixelDelta.y === 0
                                                 && event.angleDelta.x === 0
                                                 && (Math.abs(event.angleDelta.y) % 120 === 0 || (event.modifiers & Qt.AltModifier)))
                let delta = 0
                if (container.useVerticalAppGridScroll) {
                    if (Math.abs(dx) > Math.abs(dy) * 1.5) {
                        return
                    }
                    delta = dy
                } else {
                    if (dx !== 0 && Math.abs(dx) >= Math.abs(dy)) {
                        delta = dx
                    } else if (dx === 0 && isDiscreteVerticalWheel) {
                        delta = dy
                    } else {
                        return
                    }
                }
                if (delta === 0) {
                    return
                }
                folderWheelAccum += delta
                folderWheelResetTimer.restart()
                if (folderWheelAccum <= -35) {
                    folderWheelAccum = 0
                    if (folderPagesList.currentIndex < folderPopup.folderPageCount - 1) {
                        folderPagesList.currentIndex += 1
                        folderWheelCooldown.restart()
                    }
                } else if (folderWheelAccum >= 35) {
                    folderWheelAccum = 0
                    if (folderPagesList.currentIndex > 0) {
                        folderPagesList.currentIndex -= 1
                        folderWheelCooldown.restart()
                    }
                }
            }

            Timer {
                id: folderWheelCooldown
                interval: 240
                repeat: false
            }

            Timer {
                id: folderWheelResetTimer
                interval: 160
                repeat: false
                onTriggered: appGridStage.folderWheelAccum = 0
            }

            Timer {
                id: folderEdgePageTimer
                interval: 420
                repeat: true
                onTriggered: {
                    if (appGridStage.folderDragIndex < 0 || appGridStage.folderEdgeDir === 0) {
                        stop()
                        return
                    }
                    const nextPage = folderPagesList.currentIndex + appGridStage.folderEdgeDir
                    if (nextPage >= 0 && nextPage < folderPopup.folderPageCount) {
                        folderPagesList.currentIndex = nextPage
                    } else {
                        stop()
                    }
                }
            }

            Timer {
                id: edgePageTimer
                interval: 420
                repeat: true
                onTriggered: {
                    if (appGridStage.draggingGridPage < 0 || appGridStage.pendingEdgeDir === 0) {
                        stop()
                        return
                    }
                    const nextPage = appPages.currentIndex + appGridStage.pendingEdgeDir
                    if (nextPage >= 0 && nextPage < appGridStage.pageCount) {
                        appPages.currentIndex = nextPage
                        appGridStage.updateGridDrag(appGridStage.dragX, appGridStage.dragY)
                    } else {
                        stop()
                    }
                }
            }

            readonly property real reveal: container.appGridReveal
            transformOrigin: Item.Bottom
            scale: 0.90 + (0.10 * reveal)
            opacity: container.searching ? 0.0 : (reveal < 0.005 ? 0.0 : reveal)
            visible: !container.searching && (reveal > 0.004 || controller.appsMode || (controller.appsGestureInProgress === true))

            transform: Translate {
                y: (1.0 - appGridStage.reveal) * Kirigami.Units.gridUnit * 5.5
            }

            property real wheelAccum: 0

            function handleAppGridWheel(event) {
                event.accepted = true
                if (wheelCooldown.running) {
                    return
                }
                // MouseArea.onWheel delivers complete 2D angleDelta/pixelDelta for touchpad & mouse
                const dx = event.angleDelta.x !== 0 ? event.angleDelta.x : event.pixelDelta.x
                const dy = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
                const isDiscreteVerticalWheel = (event.pixelDelta.x === 0
                                                 && event.pixelDelta.y === 0
                                                 && event.angleDelta.x === 0
                                                 && (Math.abs(event.angleDelta.y) % 120 === 0 || (event.modifiers & Qt.AltModifier)))
                let delta = 0
                if (container.useVerticalAppGridScroll) {
                    if (Math.abs(dx) > Math.abs(dy) * 1.5) {
                        return
                    }
                    delta = dy
                } else {
                    if (dx !== 0 && Math.abs(dx) >= Math.abs(dy)) {
                        delta = dx
                    } else if (dx === 0 && isDiscreteVerticalWheel) {
                        delta = dy
                    } else {
                        return
                    }
                }
                if (delta === 0) {
                    return
                }
                wheelAccum += delta
                wheelResetTimer.restart()

                if (wheelAccum <= -35) {
                    wheelAccum = 0
                    if (appPages.currentIndex < appGridStage.pageCount - 1) {
                        appPages.currentIndex += 1
                        wheelCooldown.restart()
                    }
                } else if (wheelAccum >= 35) {
                    wheelAccum = 0
                    if (appPages.currentIndex > 0) {
                        appPages.currentIndex -= 1
                        wheelCooldown.restart()
                    }
                }
            }

            Timer {
                id: wheelCooldown
                interval: 260
                repeat: false
            }

            Timer {
                id: wheelResetTimer
                interval: 160
                repeat: false
                onTriggered: appGridStage.wheelAccum = 0
            }

            // Background MouseArea captures full 2D touchpad wheel events while letting clicks pass through
            MouseArea {
                id: appGridWheelArea
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                enabled: appGridStage.visible && !container.searching && appGridStage.openFolderId === ""
                onWheel: function(wheel) {
                    appGridStage.handleAppGridWheel(wheel)
                }
            }

            ListModel {
                id: appPagesModel
            }

            ListView {
                id: appPages
                anchors.fill: parent
                anchors.topMargin: (appGridStage.effectiveDotsPos === 2 && pageDots.visible)
                                   ? pageDots.height + Kirigami.Units.largeSpacing
                                   : 0
                anchors.bottomMargin: (appGridStage.effectiveDotsPos === 1 && pageDots.visible)
                                      ? pageDots.height + Kirigami.Units.largeSpacing
                                      : 0
                anchors.leftMargin: (appGridStage.effectiveDotsPos === 3 && pageDots.visible)
                                    ? pageDots.width + Kirigami.Units.largeSpacing
                                    : 0
                anchors.rightMargin: (appGridStage.effectiveDotsPos === 4 && pageDots.visible)
                                     ? pageDots.width + Kirigami.Units.largeSpacing
                                     : 0
                orientation: container.isVerticalAppGrid ? ListView.Vertical : ListView.Horizontal
                interactive: false
                snapMode: ListView.SnapOneItem
                highlightRangeMode: ListView.StrictlyEnforceRange
                highlightMoveDuration: container.mainDuration
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                onCurrentIndexChanged: appGridStage.closeContextMenu()

                property bool gridReady: false
                readonly property bool shouldPopulateGrid: container.ovFactor > 0.85
                                                           || container.appsProgress > 0.001
                                                           || controller.appsMode
                                                           || (controller.appsGestureInProgress === true)
                function syncPagesModel() {
                    const targetCount = gridReady ? Math.max(0, appGridStage.pageCount) : 0
                    if (appPagesModel.count === targetCount) {
                        return
                    }
                    const hadItems = appPagesModel.count > 0
                    const savedIndex = hadItems ? Math.max(0, currentIndex) : 0
                    while (appPagesModel.count < targetCount) {
                        appPagesModel.append({ pageSlot: appPagesModel.count })
                    }
                    while (appPagesModel.count > targetCount) {
                        appPagesModel.remove(appPagesModel.count - 1)
                    }
                    if (targetCount > 0) {
                        const targetIndex = Math.min(savedIndex, targetCount - 1)
                        if (currentIndex !== targetIndex) {
                            currentIndex = targetIndex
                        }
                    }
                }
                onGridReadyChanged: syncPagesModel()
                onShouldPopulateGridChanged: {
                    if (shouldPopulateGrid && !gridReady) {
                        gridReady = true
                    }
                }
                Component.onCompleted: {
                    if (shouldPopulateGrid && !gridReady) {
                        gridReady = true
                    }
                    syncPagesModel()
                }

                model: appPagesModel

                delegate: Item {
                    id: pageDelegate
                    required property int index
                    width: appPages.width
                    height: appPages.height

                    readonly property int countOnPage: appGridStage.itemCountOnPage(pageDelegate.index)
                    readonly property bool isTrailingNewPage: appGridStage.draggingGridPage >= 0 && pageDelegate.index === appGridStage.basePageCount

                    // Visual drop target hint on the trailing new page while dragging
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width, Kirigami.Units.gridUnit * 40)
                        height: Math.min(parent.height, Kirigami.Units.gridUnit * 22)
                        visible: pageDelegate.isTrailingNewPage && pageDelegate.countOnPage === 0
                        radius: container.plasmaPopupRadius
                        color: container.glassSurfaceSubtle
                        border.width: 2
                        border.color: container.accentBorder

                        Text {
                            anchors.centerIn: parent
                            text: "Drop here to create a new page"
                            font: Kirigami.Theme.defaultFont
                            color: container.sysText
                        }
                    }

                    Grid {
                        id: iconGrid
                        readonly property var geom: appGridStage.gridGeometryFor(parent.width, parent.height)
                        readonly property int cols: geom.cols
                        readonly property int rows: geom.rows
                        readonly property real cellW: geom.cellW
                        readonly property real cellH: geom.cellH

                        width: geom.actualW
                        height: geom.actualH
                        x: geom.gridX
                        y: geom.gridY
                        columns: cols

                        move: Transition {
                            NumberAnimation {
                                properties: "x,y"
                                duration: container.quickDuration
                                easing.type: Easing.OutCubic
                            }
                        }

                        Repeater {
                            model: appGridStage.isFreePlacement ? (pageDelegate.isTrailingNewPage ? 0 : appGridStage.itemsPerPage) : pageDelegate.countOnPage

                            delegate: Item {
                                id: appTile
                                required property int index
                                readonly property var entry: appGridStage.itemAtPageSlot(pageDelegate.index, index)
                                readonly property bool isFolder: entry.isFolder === true
                                readonly property bool isEmptySlot: entry.isEmpty === true || (!isFolder && (!entry.id || entry.id === ""))
                                readonly property bool isHovered: !isEmptySlot && appGridStage.hoveredGridPage === pageDelegate.index && appGridStage.hoveredGridSlot === index
                                readonly property bool isPressedTile: !isEmptySlot && gridPointerArea.pressed && gridPointerArea.pressPage === pageDelegate.index && gridPointerArea.pressSlot === index && appGridStage.draggingGridPage < 0
                                readonly property bool isBeingDragged: !isEmptySlot && appGridStage.draggingGridPage === pageDelegate.index && appGridStage.draggingGridSlot === index
                                readonly property bool isMergeHover: !isEmptySlot && appGridStage.draggingGridPage >= 0 && appGridStage.hoverIsMerge && appGridStage.hoverGridPage === pageDelegate.index && appGridStage.hoverGridSlot === index && !isBeingDragged
                                readonly property bool isEmptyDropTarget: isEmptySlot && appGridStage.draggingGridPage >= 0 && appGridStage.hoverGridPage === pageDelegate.index && appGridStage.hoverGridSlot === index && !appGridStage.hoverIsMerge
                                readonly property bool isSwapHover: !isEmptySlot && appGridStage.isFreePlacement && appGridStage.draggingGridPage >= 0 && !appGridStage.hoverIsMerge && appGridStage.hoverGridPage === pageDelegate.index && appGridStage.hoverGridSlot === index && !isBeingDragged
                                readonly property real labelReserve: container.showAppLabels
                                                                     ? (Kirigami.Units.gridUnit * 2.1 + Kirigami.Units.smallSpacing * 2)
                                                                     : 0
                                readonly property real maxAllowedIcon: Math.max(Kirigami.Units.iconSizes.medium,
                                                                               Math.min(iconGrid.cellW - Kirigami.Units.largeSpacing * 2,
                                                                                        iconGrid.cellH - Kirigami.Units.smallSpacing * 3 - labelReserve))
                                readonly property real iconSize: Math.max(Kirigami.Units.iconSizes.medium,
                                                                          Math.min(Kirigami.Units.iconSizes.enormous,
                                                                                   maxAllowedIcon,
                                                                                   Math.round(iconGrid.cellH * 0.46 * container.appGridIconScale)))

                                width: iconGrid.cellW
                                height: iconGrid.cellH

                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: Kirigami.Units.smallSpacing
                                    radius: container.plasmaCardRadius
                                    opacity: appTile.isBeingDragged ? 0.22 : 1.0
                                    color: appTile.isEmptySlot
                                           ? (appTile.isEmptyDropTarget ? container.glassSurfaceSubtle : "transparent")
                                           : (appTile.isMergeHover
                                              ? container.accentTint
                                              : (appTile.isBeingDragged
                                                 ? container.glassSurfaceSubtle
                                                 : (appTile.isSwapHover
                                                    ? container.glassHover
                                                    : (appTile.isPressedTile
                                                       ? container.accentTint
                                                       : (appTile.isHovered ? container.glassHover : "transparent")))))
                                    border.width: appTile.isEmptySlot
                                                  ? (appTile.isEmptyDropTarget ? 2 : 0)
                                                  : ((appTile.isMergeHover || appTile.isBeingDragged || appTile.isSwapHover || appTile.isHovered) ? (appTile.isMergeHover ? 2 : 1) : 0)
                                    border.color: appTile.isEmptySlot
                                                  ? (appTile.isEmptyDropTarget ? container.accentBorder : "transparent")
                                                  : (appTile.isMergeHover
                                                     ? container.accentBorder
                                                     : ((appTile.isBeingDragged || appTile.isSwapHover)
                                                        ? container.sysFocus
                                                        : (appTile.isHovered ? Qt.alpha(container.sysHover, 0.55) : "transparent")))
                                    scale: appTile.isEmptySlot
                                           ? 1.0
                                           : (appTile.isMergeHover
                                              ? 1.08
                                              : (appTile.isPressedTile ? 0.97 : ((appTile.isHovered || appTile.isSwapHover) ? 1.03 : 1.0)))

                                    Behavior on color { ColorAnimation { duration: container.quickDuration } }
                                    Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: container.quickDuration } }

                                    Column {
                                        visible: !appTile.isEmptySlot
                                        anchors.centerIn: parent
                                        width: parent.width - Kirigami.Units.largeSpacing * 2
                                        spacing: Kirigami.Units.smallSpacing * 2

                                        Kirigami.Icon {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: appTile.iconSize
                                            height: appTile.iconSize
                                            visible: !appTile.isFolder
                                            source: appTile.entry.iconName || "application-x-executable"
                                        }

                                        Rectangle {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: appTile.iconSize
                                            height: appTile.iconSize
                                            visible: appTile.isFolder
                                            radius: container.plasmaCardRadius
                                            color: container.glassSurface
                                            border.width: 1
                                            border.color: container.glassBorder

                                            Grid {
                                                id: miniPreviewGrid
                                                anchors.centerIn: parent
                                                columns: 2
                                                spacing: Kirigami.Units.smallSpacing
                                                readonly property real miniSize: Math.max(12, Math.floor((parent.width - Kirigami.Units.smallSpacing * 3) / 2))

                                                Repeater {
                                                    model: Math.min(4, (appTile.entry.previewIcons || []).length)

                                                    Kirigami.Icon {
                                                        required property int index
                                                        width: miniPreviewGrid.miniSize
                                                        height: miniPreviewGrid.miniSize
                                                        source: (appTile.entry.previewIcons || [])[index] || "application-x-executable"
                                                    }
                                                }
                                            }
                                        }

                                        Text {
                                            visible: container.showAppLabels
                                            width: parent.width
                                            horizontalAlignment: Text.AlignHCenter
                                            text: appTile.entry.name || ""
                                            font: Kirigami.Theme.smallFont
                                            color: container.sysText
                                            elide: Text.ElideRight
                                            maximumLineCount: 2
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Single pointer-grab MouseArea over appPages prevents drag loss during live swaps or cross-page moves
                MouseArea {
                    id: gridPointerArea
                    anchors.fill: parent
                    z: 10
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    enabled: appGridStage.visible && !container.searching && appGridStage.openFolderId === ""
                    cursorShape: appGridStage.draggingGridPage >= 0
                                 ? Qt.ClosedHandCursor
                                 : (appGridStage.hoveredGridSlot >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor)

                    property real pressX: 0
                    property real pressY: 0
                    property bool dragStarted: false
                    property int pressPage: -1
                    property int pressSlot: -1
                    property var pressData: ({})

                    onWheel: function(wheel) {
                        appGridStage.handleAppGridWheel(wheel)
                    }

                    onExited: {
                        appGridStage.hoveredGridPage = -1
                        appGridStage.hoveredGridSlot = -1
                    }

                    onPressed: function(mouse) {
                        if (mouse.button === Qt.RightButton) {
                            dragStarted = false
                            pressPage = -1
                            pressSlot = -1
                            pressData = ({})
                            const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                            appGridStage.openContextMenuAt(mouse.x + appPages.x, mouse.y + appPages.y, hit)
                            return
                        }
                        if (appGridStage.contextMenuOpen) {
                            appGridStage.closeContextMenu()
                            dragStarted = false
                            pressPage = -1
                            pressSlot = -1
                            pressData = ({})
                            return
                        }
                        pressX = mouse.x
                        pressY = mouse.y
                        dragStarted = false
                        const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                        if (hit.inBounds && hit.slot >= 0) {
                            pressPage = hit.page
                            pressSlot = hit.slot
                            pressData = appGridStage.itemAtPageSlot(hit.page, hit.slot)
                        } else {
                            pressPage = -1
                            pressSlot = -1
                            pressData = ({})
                        }
                    }

                    onPositionChanged: function(mouse) {
                        if (pressed && appGridStage.hasFolderApi && pressSlot >= 0) {
                            if (!dragStarted) {
                                if (Math.hypot(mouse.x - pressX, mouse.y - pressY) >= 10) {
                                    dragStarted = true
                                    appGridStage.startGridDrag(pressPage, pressSlot, pressData, mouse.x + appPages.x, mouse.y + appPages.y)
                                }
                            } else {
                                appGridStage.updateGridDrag(mouse.x + appPages.x, mouse.y + appPages.y)
                            }
                            return
                        }
                        const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                        appGridStage.hoveredGridPage = (hit.inBounds && hit.slot >= 0) ? hit.page : -1
                        appGridStage.hoveredGridSlot = (hit.inBounds && hit.slot >= 0) ? hit.slot : -1
                    }

                    onReleased: function(mouse) {
                        if (dragStarted) {
                            dragStarted = false
                            pressPage = -1
                            pressSlot = -1
                            appGridStage.finishGridDrag()
                            return
                        }
                        if (pressSlot >= 0 && containsMouse) {
                            const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                            if (hit.inBounds && hit.slot === pressSlot && hit.page === pressPage) {
                                if (pressData.isFolder === true) {
                                    const g = appGridStage.gridGeometry()
                                    const col = pressSlot % g.cols
                                    const row = Math.floor(pressSlot / g.cols)
                                    appGridStage.openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                                    appGridStage.openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                                    appGridStage.openFolderId = pressData.id || ""
                                } else if (appGridStage.hasFolderApi) {
                                    controller.launchAppId(pressData.id || "")
                                } else {
                                    controller.launchApp(pressPage * appGridStage.itemsPerPage + pressSlot)
                                }
                            }
                        }
                        pressPage = -1
                        pressSlot = -1
                    }

                    onCanceled: {
                        pressPage = -1
                        pressSlot = -1
                        if (dragStarted) {
                            dragStarted = false
                            appGridStage.cancelGridDrag()
                        }
                    }
                }
            }

            // Pagination indicator dots (includes trailing '+' drop indicator while dragging)
            Grid {
                id: pageDots
                readonly property bool isVertDots: appGridStage.effectiveDotsPos === 3 || appGridStage.effectiveDotsPos === 4
                columns: isVertDots ? 1 : Math.max(1, appGridStage.pageCount)
                spacing: Kirigami.Units.largeSpacing
                x: {
                    if (appGridStage.effectiveDotsPos === 3) {
                        return 0
                    }
                    if (appGridStage.effectiveDotsPos === 4) {
                        return parent.width - width
                    }
                    return (parent.width - width) / 2
                }
                y: {
                    if (appGridStage.effectiveDotsPos === 2) {
                        return 0
                    }
                    if (appGridStage.effectiveDotsPos === 1) {
                        return parent.height - height
                    }
                    return (parent.height - height) / 2
                }
                visible: appGridStage.effectiveDotsPos !== 5 && appGridStage.pageCount > 1

                Repeater {
                    model: appGridStage.pageCount

                    Rectangle {
                        required property int index
                        readonly property bool isActive: index === appPages.currentIndex
                        readonly property bool isTrailingDot: appGridStage.draggingGridPage >= 0 && index === appGridStage.basePageCount
                        width: !pageDots.isVertDots && isActive
                               ? Kirigami.Units.gridUnit * 1.2
                               : Kirigami.Units.smallSpacing * 2
                        height: pageDots.isVertDots && isActive
                                ? Kirigami.Units.gridUnit * 1.2
                                : Kirigami.Units.smallSpacing * 2
                        radius: Math.min(width, height) / 2
                        color: isActive
                               ? container.sysAccent
                               : (isTrailingDot
                                  ? container.accentTint
                                  : Qt.alpha(container.sysText, dotMouse.containsMouse ? 0.65 : 0.34))
                        border.width: isTrailingDot ? 1 : 0
                        border.color: container.accentBorder

                        Behavior on width { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                        Behavior on height { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: container.quickDuration } }

                        MouseArea {
                            id: dotMouse
                            anchors.fill: parent
                            anchors.margins: -Kirigami.Units.smallSpacing
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: appPages.currentIndex = index
                        }
                    }
                }
            }

            // Floating drag proxy for App Grid reordering and folder creation
            Rectangle {
                id: gridDragProxy
                visible: appGridStage.draggingGridPage >= 0
                z: 60
                readonly property var proxyGeom: appGridStage.gridGeometry()
                width: Math.min(Kirigami.Units.gridUnit * 8, proxyGeom.cellW)
                height: Math.min(Kirigami.Units.gridUnit * 8, proxyGeom.cellH)
                x: appGridStage.dragX - width / 2
                y: appGridStage.dragY - height / 2
                radius: container.plasmaCardRadius
                color: appGridStage.hoverIsMerge ? container.accentTint : container.glassSurfaceStrong
                border.width: 1
                border.color: appGridStage.hoverIsMerge ? container.accentBorder : container.sysFocus
                opacity: 0.90
                scale: 1.06

                readonly property real labelReserve: container.showAppLabels
                                                     ? (Kirigami.Units.gridUnit * 2.1 + Kirigami.Units.smallSpacing * 2)
                                                     : 0
                readonly property real maxAllowedIcon: Math.max(Kirigami.Units.iconSizes.medium,
                                                               Math.min(width - Kirigami.Units.largeSpacing * 2,
                                                                        height - Kirigami.Units.smallSpacing * 3 - labelReserve))
                readonly property real proxyIconSize: Math.max(Kirigami.Units.iconSizes.medium,
                                                               Math.min(Kirigami.Units.iconSizes.enormous,
                                                                        maxAllowedIcon,
                                                                        Math.round(height * 0.46 * container.appGridIconScale)))

                Column {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.largeSpacing * 2
                    spacing: Kirigami.Units.smallSpacing * 2

                    Kirigami.Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: gridDragProxy.proxyIconSize
                        height: gridDragProxy.proxyIconSize
                        visible: appGridStage.draggingItemData.isFolder !== true
                        source: appGridStage.draggingItemData.iconName || "application-x-executable"
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: gridDragProxy.proxyIconSize
                        height: gridDragProxy.proxyIconSize
                        visible: appGridStage.draggingItemData.isFolder === true
                        radius: container.plasmaCardRadius
                        color: container.glassSurface
                        border.width: 1
                        border.color: container.glassBorder

                        Grid {
                            id: proxyMiniGrid
                            anchors.centerIn: parent
                            columns: 2
                            spacing: Kirigami.Units.smallSpacing
                            readonly property real miniSize: Math.max(12, Math.floor((parent.width - Kirigami.Units.smallSpacing * 3) / 2))

                            Repeater {
                                model: Math.min(4, (appGridStage.draggingItemData.previewIcons || []).length)

                                Kirigami.Icon {
                                    required property int index
                                    width: proxyMiniGrid.miniSize
                                    height: proxyMiniGrid.miniSize
                                    source: (appGridStage.draggingItemData.previewIcons || [])[index] || "application-x-executable"
                                }
                            }
                        }
                    }

                    Text {
                        visible: container.showAppLabels
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: appGridStage.draggingItemData.name || ""
                        font: Kirigami.Theme.smallFont
                        color: container.sysText
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Plasma-styled Folder Popup Overlay
            Item {
                id: folderPopupOverlay
                anchors.fill: parent
                z: 40
                readonly property bool isOpen: appGridStage.openFolderId !== "" && !container.searching && appGridStage.hasFolderApi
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

                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(container.sysBg, 0.36)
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
                    x: container.folderPopupPosition === 1
                       ? Math.max(8, Math.min(folderPopupOverlay.width - width - 8, Math.round(appGridStage.openFolderOriginX - width / 2)))
                       : Math.round((folderPopupOverlay.width - width) / 2)
                    y: container.folderPopupPosition === 1
                       ? Math.max(8, Math.min(folderPopupOverlay.height - height - 8, Math.round(appGridStage.openFolderOriginY - height / 2)))
                       : Math.round((folderPopupOverlay.height - height) / 2)
                    z: 45
                    readonly property int folderCols: container.folderCols
                    readonly property int folderRows: container.folderRows
                    readonly property int itemsPerFolderPage: folderCols * folderRows
                    readonly property int folderPageCount: Math.max(1, Math.ceil(appGridStage.openFolderApps.length / itemsPerFolderPage))
                    readonly property real cellW: Math.round(Kirigami.Units.gridUnit * 6.4)
                    readonly property real cellH: Math.round(Kirigami.Units.gridUnit * 6.0)
                    readonly property real dotsReserveH: container.folderViewMode === 0 ? Kirigami.Units.gridUnit * 1.4 : 0

                    onFolderPageCountChanged: {
                        if (folderPagesList.currentIndex >= folderPageCount) {
                            folderPagesList.currentIndex = Math.max(0, folderPageCount - 1)
                        }
                    }

                    width: Math.min(appGridStage.width * 0.90, folderCols * cellW + Kirigami.Units.largeSpacing * 4)
                    height: Math.min(appGridStage.height * 0.88, folderHeader.height + Kirigami.Units.largeSpacing * 5 + folderRows * cellH + dotsReserveH)
                    radius: container.plasmaPopupRadius
                    color: container.glassSurfaceStrong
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
                                                readonly property bool isHovered: appGridStage.folderHoveredIndex === appIndex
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
                                                            width: Kirigami.Units.iconSizes.large
                                                            height: Kirigami.Units.iconSizes.large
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
                                                        visible: pagedFolderAppTile.isHovered && appGridStage.folderDragIndex < 0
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
                                            readonly property bool isHovered: appGridStage.folderHoveredIndex === index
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
                                                        width: Kirigami.Units.iconSizes.large
                                                        height: Kirigami.Units.iconSizes.large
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
                                                    visible: scrollFolderAppTile.isHovered && appGridStage.folderDragIndex < 0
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
                                acceptedButtons: Qt.LeftButton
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
                                    pressX = mouse.x
                                    pressY = mouse.y
                                    dragStarted = false
                                    const hit = appGridStage.folderHitAt(mouse.x, mouse.y)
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
                                    if (pressed && pressIdx >= 0) {
                                        const stagePt = mapToItem(appGridStage, mouse.x, mouse.y)
                                        if (!dragStarted) {
                                            if (Math.hypot(mouse.x - pressX, mouse.y - pressY) >= 10) {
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
                                    if (dragStarted) {
                                        dragStarted = false
                                        pressIdx = -1
                                        pressHit = null
                                        appGridStage.finishFolderDrag()
                                        return
                                    }
                                    if (pressIdx >= 0 && containsMouse && appGridStage.hasFolderApi && appGridStage.openFolderId !== "") {
                                        const hit = appGridStage.folderHitAt(mouse.x, mouse.y)
                                        if (hit && hit.idx === pressIdx) {
                                            if (appGridStage.isInsideFolderRemoveCorner(hit, mouse.x, mouse.y)) {
                                                controller.appsModel.removeAppFromFolder(appGridStage.openFolderId, pressApp.id || "", appPages.currentIndex)
                                            } else {
                                                controller.launchAppId(pressApp.id || "")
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

            // Floating drag proxy when dragging an app inside/out of a folder popup
            Rectangle {
                id: folderDragProxy
                visible: appGridStage.folderDragIndex >= 0
                z: 65
                width: Kirigami.Units.gridUnit * 6.0
                height: Kirigami.Units.gridUnit * 5.6
                x: appGridStage.folderDragX - width / 2
                y: appGridStage.folderDragY - height / 2
                radius: container.plasmaCardRadius
                color: appGridStage.folderDragOutside ? container.accentTint : container.glassSurfaceStrong
                border.width: 1
                border.color: appGridStage.folderDragOutside ? container.accentBorder : container.sysFocus
                opacity: 0.92
                scale: 1.06

                Column {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.largeSpacing * 2
                    spacing: Kirigami.Units.smallSpacing * 2

                    Kirigami.Icon {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Kirigami.Units.iconSizes.large
                        height: Kirigami.Units.iconSizes.large
                        source: appGridStage.folderDragApp.iconName || "application-x-executable"
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: appGridStage.folderDragApp.name || ""
                        font: Kirigami.Theme.smallFont
                        color: container.sysText
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                    }
                }
            }

            // Frosted-glass right-click context menu for App Grid tiles & pages
            Item {
                id: gridContextMenuOverlay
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
        }

        // E. Instant Frosted Search Results (tracks searchPill & workspace strip cleanly on all edges!)
        Rectangle {
            id: searchPanel
            readonly property real panelMinY: container.safeTop + primaryLayer.smallGap
                                             + (primaryLayer.searchAtTop ? (primaryLayer.searchHeight + primaryLayer.largeGap) : 0)
                                             + ((primaryLayer.stripVisibleForSearch && container.effectiveStripSide === 1) ? (workspaceStrip.height + primaryLayer.largeGap) : 0)
            readonly property real panelMaxBottom: primaryLayer.height - primaryLayer.baseBottom - primaryLayer.smallGap
                                                   - (primaryLayer.searchAtBottom ? (primaryLayer.searchHeight + primaryLayer.largeGap) : 0)
                                                   - ((primaryLayer.stripVisibleForSearch && container.effectiveStripSide === 2) ? (workspaceStrip.height + primaryLayer.largeGap) : 0)
            readonly property real maxPanelH: Math.max(Kirigami.Units.gridUnit * 6, panelMaxBottom - panelMinY)
            property real activePanelH: Kirigami.Units.gridUnit * 6
            property bool heightAnimReady: false
            readonly property real desiredPanelH: Math.min(maxPanelH, Math.max(Kirigami.Units.gridUnit * 6, searchResultsList.contentHeight + Kirigami.Units.largeSpacing * 3))
            onDesiredPanelHChanged: {
                if (container.searching && container.modelFiltering && (controller.overviewActive === true) && searchResultsList.model !== null) {
                    activePanelH = desiredPanelH
                }
            }
            onVisibleChanged: {
                if (!visible) {
                    heightAnimReady = false
                }
            }
            Connections {
                target: container
                function onSearchingChanged() {
                    if (container.searching) {
                        searchPanel.activePanelH = searchPanel.desiredPanelH
                        searchPanel.heightAnimReady = true
                    }
                }
            }
            width: Math.min(primaryLayer.searchAvailW, Math.max(searchPill.width, Kirigami.Units.gridUnit * 34))
            height: activePanelH
            x: Math.max(primaryLayer.searchLeftReserved,
                        Math.min(primaryLayer.width - primaryLayer.searchRightReserved - width,
                                 Math.round(searchPill.x + (searchPill.width - width) / 2)))
            y: primaryLayer.searchAtBottom ? (panelMaxBottom - height) : panelMinY
            radius: container.plasmaPopupRadius
            z: 16
            color: container.glassSurfaceStrong
            border.width: 1
            border.color: container.glassBorder
            clip: true
            opacity: {
                const raw = (container.searchBarPosition !== 3) ? (container.searchReveal * container.exitFastFade) : 0.0
                return raw < 0.005 ? 0.0 : raw
            }
            visible: container.searchBarPosition !== 3 && opacity > 0.005
            transformOrigin: primaryLayer.searchAtBottom ? Item.Bottom : Item.Top
            scale: 0.97 + (0.03 * container.searchReveal)
            transform: Translate {
                y: (1.0 - container.searchReveal) * (primaryLayer.searchAtBottom ? Kirigami.Units.gridUnit * 0.8 : -Kirigami.Units.gridUnit * 0.8)
            }
            layer.enabled: visible
            layer.smooth: true

            Behavior on height {
                enabled: searchPanel.heightAnimReady && container.searching && (controller.overviewActive === true) && searchPanel.visible && container.quickDuration > 0
                NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic }
            }

            Text {
                anchors.centerIn: parent
                visible: container.searching && controller.appsModel.count === 0
                text: "No matching applications"
                font: Kirigami.Theme.defaultFont
                color: container.sysSubText
            }

            ListView {
                id: searchResultsList
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing * 1.5
                spacing: Kirigami.Units.smallSpacing
                clip: true
                model: container.modelFiltering ? controller.appsModel : null
                currentIndex: 0

                delegate: Rectangle {
                    id: resRow
                    required property int index
                    required property string name
                    required property string comment
                    required property string iconName

                    readonly property bool isCurrent: index === searchResultsList.currentIndex
                    width: searchResultsList.width
                    height: Kirigami.Units.gridUnit * 3
                    radius: container.plasmaFrameRadius
                    color: isCurrent
                           ? container.accentTint
                           : (resMouse.containsMouse ? container.glassHover : "transparent")
                    border.width: (isCurrent || resMouse.containsMouse) ? 1 : 0
                    border.color: isCurrent
                                  ? container.accentBorder
                                  : (resMouse.containsMouse ? Qt.alpha(container.sysHover, 0.55) : "transparent")

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.largeSpacing * 1.5
                        anchors.rightMargin: Kirigami.Units.largeSpacing * 1.5
                        spacing: Kirigami.Units.largeSpacing * 1.5

                        Kirigami.Icon {
                            source: resRow.iconName
                            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                Layout.fillWidth: true
                                text: resRow.name
                                font.family: Kirigami.Theme.defaultFont.family
                                font.pointSize: Kirigami.Theme.defaultFont.pointSize
                                font.bold: true
                                color: container.sysText
                                elide: Text.ElideRight
                            }

                            Text {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: resRow.comment
                                font: Kirigami.Theme.smallFont
                                color: container.sysSubText
                                elide: Text.ElideRight
                            }
                        }
                    }

                    MouseArea {
                        id: resMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: searchResultsList.currentIndex = resRow.index
                        onClicked: controller.launchApp(resRow.index)
                    }
                }
            }
        }

        // F. Real System Plasma Panels & Dock (configurable via SystemPanelsMode)
        Item {
            id: systemPanelsLayer
            anchors.fill: parent
            z: 25
            visible: container.systemPanelsMode !== 3

            Repeater {
                model: KWinComponents.WindowFilterModel {
                    windowModel: stackModel
                    screenName: targetScreen.name
                    minimizedWindows: true
                    windowType: KWinComponents.WindowFilterModel.Dock
                }

                KWinComponents.WindowThumbnail {
                    id: panelThumb
                    readonly property bool isBottomPanel: (model.window.y - targetScreen.geometry.y) > (targetScreen.geometry.height * 0.5)
                    readonly property bool isTopPanel: !isBottomPanel && (model.window.y - targetScreen.geometry.y) < (targetScreen.geometry.height * 0.25)
                    property bool wasHiddenOnOpen: model.window.hidden === true
                    Component.onCompleted: {
                        wasHiddenOnOpen = (model.window.hidden === true)
                    }
                    visible: model.window.width > 0
                             && model.window.height > 0
                             && (container.systemPanelsMode === 0
                                 || (container.systemPanelsMode === 1 && !isBottomPanel)
                                 || (container.systemPanelsMode === 2 && isBottomPanel))
                    wId: model.window.internalId
                    x: model.window.x - targetScreen.geometry.x
                    y: (model.window.y - targetScreen.geometry.y)
                       + (wasHiddenOnOpen
                          ? (isBottomPanel
                             ? (1.0 - container.ovFactor) * (model.window.height + Kirigami.Units.largeSpacing * 2)
                             : (isTopPanel
                                ? -(1.0 - container.ovFactor) * (model.window.height + Kirigami.Units.largeSpacing * 2)
                                : 0))
                          : 0)
                    width: model.window.width
                    height: model.window.height
                    opacity: wasHiddenOnOpen ? container.ovFactor : 1.0

                    // Absorb stray QML clicks during opening/closing frames so they never hit backdrop
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: function(mouse) { mouse.accepted = true }
                        onClicked: function(mouse) {
                            mouse.accepted = true
                            if (panelThumb.isBottomPanel && controller.closeOnDockClick) {
                                controller.deactivate()
                            }
                        }
                    }
                }
            }
        }
    }
}
