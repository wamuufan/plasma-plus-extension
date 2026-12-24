import QtQuick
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

    // Handed to the primary layer. "container: container" would refer to the new object's own property.
    readonly property Item sceneRoot: container
    property alias expoArea: expoArea
    property alias stackModel: stackModel
    property alias desktopModel: desktopModel

    // Parts of the primary layer used by the key handling below; null on secondary screens
    readonly property Item primaryLayer: primaryLoader.item
    readonly property Item appGridStage: primaryLayer ? primaryLayer.appGridStage : null
    readonly property Item appPages: appGridStage ? appGridStage.appPages : null
    readonly property Item folderTitleInput: appGridStage ? appGridStage.folderTitleInput : null
    readonly property Item searchInput: primaryLayer ? primaryLayer.searchInput : null
    readonly property Item searchResultsList: primaryLayer ? primaryLayer.searchResultsList : null

    // All options by kwinrc key, see src/overviewconfig.h
    readonly property var opt: controller.options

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
    readonly property real surfaceOpacity: opt.SurfaceOpacityPct / 100.0
    readonly property color glassSurface: Qt.alpha(sysBg, Math.min(1.0, (isDarkScheme ? 0.62 : 0.76) * surfaceOpacity))
    readonly property color glassSurfaceStrong: Qt.alpha(sysBg, Math.min(1.0, (isDarkScheme ? 0.78 : 0.86) * surfaceOpacity))
    readonly property color glassSurfaceSubtle: Qt.alpha(sysAltBg, Math.min(1.0, (isDarkScheme ? 0.34 : 0.48) * surfaceOpacity))
    readonly property color glassHover: Qt.alpha(sysText, isDarkScheme ? 0.14 : 0.10)
    readonly property color glassPressed: Qt.alpha(sysText, isDarkScheme ? 0.22 : 0.16)
    readonly property color glassBorder: Qt.alpha(sysText, isDarkScheme ? 0.16 : 0.18)
    readonly property color glassBorderHover: Qt.alpha(sysText, isDarkScheme ? 0.30 : 0.28)
    readonly property color accentTint: Qt.alpha(sysAccent, isDarkScheme ? 0.36 : 0.24)
    readonly property color accentBorder: Qt.alpha(sysAccent, 0.88)

    // KDE Plasma / Breeze corner radius tokens
    readonly property real radiusScale: opt.CornerRadiusPct / 100.0
    readonly property real plasmaFrameRadius: Math.max(4, Kirigami.Units.cornerRadius) * radiusScale
    readonly property real plasmaCardRadius: Math.max(6, Kirigami.Units.cornerRadius * 1.5) * radiusScale
    readonly property real plasmaPopupRadius: Math.max(8, Kirigami.Units.cornerRadius * 2) * radiusScale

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
            } else if (appGridStage && appGridStage.openFolderId !== "") {
                appGridStage.commitFolderTitle()
                appGridStage.openFolderId = ""
            } else if (controller.appsMode) {
                controller.closeAppsMode()
            } else {
                controller.deactivate()
            }
        }
    }

    // The search field only mirrors controller.searchText. Always edit the controller: assigning
    // searchInput.text would break that binding and skip onTextEdited, so nothing would be searched.
    function editSearchText(text) {
        controller.searchText = text
        searchResultsList.currentIndex = 0
        searchInput.forceActiveFocus()
    }

    function launchCurrentSearchResult() {
        if (searching && controller.appsModel.count > 0) {
            controller.launchApp(searchResultsList.currentIndex >= 0 ? searchResultsList.currentIndex : 0)
            return true
        }
        return false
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
        if (!isRealPrimaryScreen || !primaryLayer) return
        if ((event.modifiers & Qt.MetaModifier)
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
                && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            if (controller.handleMetaNumberKey(event.key - Qt.Key_0)) {
                event.accepted = true
                return
            }
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (launchCurrentSearchResult()) {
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
            editSearchText(controller.searchText.slice(0, -1))
            event.accepted = true
        } else if (container.searchBarPosition !== 3 && (container.opt.TypeToSearch || container.searchBarPosition === 2) && event.text.length > 0 && event.text >= " " && event.text !== "\u007f" && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                   && event.key !== Qt.Key_Escape && event.key !== Qt.Key_Tab && !searchInput.activeFocus) {
            editSearchText(controller.searchText + event.text)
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
        color: Qt.alpha(container.sysBg, Math.min(1.0, (container.isDarkScheme ? 0.30 : 0.24) * container.opt.BackgroundTintPct / 100.0) * container.ovFactor)
    }

    // Click empty backdrop according to configured BackdropClickAction
    MouseArea {
        anchors.fill: parent
        onClicked: container.handleBackdropClicked()
        onWheel: function(wheel) { container.handleOverviewDesktopWheel(wheel) }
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
        minimizedWindows: container.opt.ShowMinimizedWindows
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
    // Only the primary screen builds this layer; other screens would create it just to keep it hidden.
    Loader {
        id: primaryLoader
        anchors.fill: parent
        active: container.isRealPrimaryScreen
        sourceComponent: PrimaryLayer {
            container: sceneRoot
        }
    }
}
