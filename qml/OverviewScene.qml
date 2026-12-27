import QtQuick
import QtQuick.Effects
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWinComponents
import org.kde.kwin.private.effects
import org.plasmaplus.private 1.0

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
    property alias wallpaperSource: wallpaperSource
    property alias menu: sceneMenu

    // Parts of the primary layer used by the key handling below; null on secondary screens
    readonly property Item primaryLayer: primaryLoader.item
    readonly property Item appGridStage: primaryLayer ? primaryLayer.appGridStage : null
    readonly property Item folderTitleInput: appGridStage ? appGridStage.folderTitleInput : null
    readonly property Item searchInput: primaryLayer ? primaryLayer.searchInput : null
    readonly property Item searchResultsList: primaryLayer ? primaryLayer.searchResultsList : null

    // All options by kwinrc key, see src/overviewconfig.h
    readonly property var opt: controller.options

    function colorOption(value, systemColor) {
        return value < 0 ? systemColor : Qt.rgba(((value >> 16) & 255) / 255, ((value >> 8) & 255) / 255, (value & 255) / 255, 1)
    }

    readonly property color sysBg: Kirigami.Theme.backgroundColor
    readonly property color sysAltBg: Kirigami.Theme.alternateBackgroundColor
    readonly property color sysText: Kirigami.Theme.textColor
    readonly property color sysSubText: Kirigami.Theme.disabledTextColor
    readonly property color sysAccent: colorOption(opt.AccentColor, Kirigami.Theme.highlightColor)
    readonly property color sysHighlightText: Kirigami.Theme.highlightedTextColor
    readonly property color sysHover: colorOption(opt.AccentColor, Kirigami.Theme.hoverColor)
    readonly property color sysFocus: colorOption(opt.AccentColor, Kirigami.Theme.focusColor)
    readonly property color tintColor: colorOption(opt.BackgroundColor, sysBg)
    readonly property bool isDarkScheme: sysBg.hslLightness < 0.5

    // Derived dynamic frosted-glass palette (zero hardcoded RGB values)
    readonly property real surfaceOpacity: opt.SurfaceOpacityPct / 100.0
    readonly property real borderOpacity: opt.BorderOpacityPct / 100.0
    readonly property color glassSurface: Qt.alpha(sysBg, Math.min(1.0, (isDarkScheme ? 0.62 : 0.76) * surfaceOpacity))
    readonly property color glassSurfaceStrong: Qt.alpha(sysBg, Math.min(1.0, (isDarkScheme ? 0.78 : 0.86) * surfaceOpacity))
    readonly property color glassSurfaceSubtle: Qt.alpha(sysAltBg, Math.min(1.0, (isDarkScheme ? 0.34 : 0.48) * surfaceOpacity))
    readonly property color menuSurface: Qt.alpha(sysBg, Math.max(0.94, Math.min(1.0, surfaceOpacity)))
    readonly property color glassHover: Qt.alpha(sysText, isDarkScheme ? 0.14 : 0.10)
    readonly property color glassPressed: Qt.alpha(sysText, isDarkScheme ? 0.22 : 0.16)
    readonly property color glassBorder: Qt.alpha(sysText, Math.min(1.0, (isDarkScheme ? 0.16 : 0.18) * borderOpacity))
    readonly property color glassBorderHover: Qt.alpha(sysText, Math.min(1.0, (isDarkScheme ? 0.30 : 0.28) * borderOpacity))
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
    readonly property int appsDuration: Math.round(mainDuration * opt.AppGridAnimPct / 100.0)
    readonly property int switchDuration: Math.round(mainDuration * opt.DesktopSwitchAnimPct / 100.0)
    readonly property int mainEasing: [Easing.OutCubic, Easing.OutExpo, Easing.InOutCubic, Easing.OutSine, Easing.Linear][opt.AnimationCurve]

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

    // Moves the window, if there is one, to the new desktop
    function addDesktop(win) {
        controller.createDesktop(win, Array.from(KWinComponents.Workspace.desktops || [], function(d) { return d.name }))
    }

    function switchDesktopBy(step) {
        const list = KWinComponents.Workspace.desktops || []
        let next = currentDesktopIndex + step
        if (wrapDesktops && list.length > 0) {
            next = ((next % list.length) + list.length) % list.length
        }
        if (next >= 0 && next < list.length) {
            setScreenDesktop(list[next])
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
    readonly property bool searching: controller.searchText.trim().length > 0

    readonly property int desktopCount: Math.max(1, (KWinComponents.Workspace.desktops || []).length)
    readonly property int effDesktopCols: Math.max(1, controller.effectiveDesktopColumns)
    readonly property int effDesktopRows: Math.max(1, controller.effectiveDesktopRows)
    readonly property bool isVerticalLayout: effDesktopRows > 1 && effDesktopCols === 1
    readonly property bool wrapDesktops: controller.wrapAroundDesktops

    function desktopCoords(idx) {
        // Touch grid-related properties so bindings re-evaluate on KWin layout changes
        const cols = container.effDesktopCols
        const dependencies = [container.effDesktopRows, container.desktopCount]
        const pt = controller.desktopGridCoordsByIndex(idx)
        if (dependencies.length > 0 && pt.x >= 0 && pt.y >= 0) {
            return { col: pt.x, row: pt.y }
        }
        return { col: idx % cols, row: Math.floor(idx / cols) }
    }

    readonly property bool wallpaperCards: opt.OverviewStyle === 1
    readonly property bool showWorkspaceStrip: opt.ShowWorkspaceStrip && !(opt.HideStripWhenSingle && desktopCount < 2)
    readonly property int effectiveStripSide: opt.WorkspaceStripPosition === 0 ? (isVerticalLayout ? 4 : 1) : opt.WorkspaceStripPosition
    readonly property int workspaceStripAlignment: opt.WorkspaceStripAlignment
    readonly property real workspaceStripScale: opt.WorkspaceStripScalePct / 100.0
    readonly property bool showWorkspaceStripInApps: opt.ShowWorkspaceStripInApps

    readonly property bool showAdjacentPeeks: opt.ShowAdjacentPeeks
    readonly property real adjacentPeekFraction: opt.AdjacentPeekSizePct / 100.0

    readonly property int searchBarPosition: opt.SearchBarPosition
    readonly property int systemPanelsMode: opt.SystemPanelsMode
    readonly property int gridCols: opt.AppGridColumns
    readonly property int gridRows: opt.AppGridRows
    readonly property bool isVerticalAppGrid: opt.AppGridOrientation === 1
    readonly property bool useVerticalAppGridScroll: opt.AppGridScrollAxis === 2 || (opt.AppGridScrollAxis === 0 && isVerticalAppGrid)
    readonly property real appGridIconScale: opt.AppGridIconScalePct / 100.0
    readonly property bool showAppLabels: opt.ShowAppLabels
    readonly property int folderViewMode: opt.FolderViewMode
    readonly property bool dragFolderMergeEnabled: opt.FolderMode === 0
    readonly property bool foldersEnabled: opt.FolderMode !== 2
    readonly property bool desktopGesturing: controller.desktopGestureInProgress
    readonly property real desktopGestureDelta: controller.desktopGestureOffset
    property real overviewWheelAccum: 0

    // =========================================================================
    // RUNNING APPLICATIONS AND WINDOWS
    // =========================================================================
    property var runningApps: ({}) // application ID -> its windows

    function taskWindows() {
        const result = []
        const all = KWinComponents.Workspace.windows || []
        for (let i = 0; i < all.length; ++i) {
            const win = all[i]
            if (win && !win.deleted && !win.skipTaskbar && (win.normalWindow || win.dialog)) {
                result.push(win)
            }
        }
        return result
    }

    function refreshWindows() {
        if (!container.isRealPrimaryScreen) {
            return
        }
        const map = {}
        const windows = taskWindows()
        for (const win of windows) {
            const appId = controller.appsModel.appIdForWindow(win.desktopFileName || "", String(win.resourceClass || ""))
            if (appId !== "") {
                map[appId] = (map[appId] || []).concat([win])
            }
        }
        runningApps = map
        if (container.searching) {
            controller.searchModel.setWindows(windows)
        }
    }

    // Older KWin versions have no such limit
    function limitWindowScale(layout) {
        if (layout.maxScale !== undefined) {
            layout.maxScale = Qt.binding(function() { return container.opt.WindowMaxScalePct / 100.0 })
        }
    }

    onSearchingChanged: {
        if (searching) {
            refreshWindows()
        } else if (isRealPrimaryScreen && controller.overviewActive) {
            container.forceActiveFocus() // the keyboard goes back to windows and icons
        }
    }

    function activateWindow(win) {
        if (!win) {
            return
        }
        if (win.minimized) {
            win.minimized = false
        }
        KWinComponents.Workspace.activeWindow = win
        controller.deactivate()
    }

    // Switches to a running application or starts it, depending on the settings
    function openApp(appId, newInstance) {
        const windows = (container.runningApps[appId] || []).filter(function(win) { return win && !win.deleted })
        if (!newInstance && opt.RunningAppClickAction === 0 && windows.length > 0) {
            activateWindow(windows.reduce(function(a, b) { return b.stackingOrder > a.stackingOrder ? b : a }))
        } else {
            controller.launchAppId(appId)
        }
    }

    function openSearchResult(row, newInstance) {
        const result = controller.searchModel.get(row)
        if (result.kind === SearchModel.Window) {
            activateWindow(result.window)
        } else if (result.kind === SearchModel.Application) {
            openApp(result.appId, newInstance)
        } else if (result.kind !== undefined) {
            controller.activateSearchResult(row)
        }
    }

    // Menu entries that are the same wherever an application is shown
    function appMenuEntries(appId) {
        const entries = []
        const windows = container.runningApps[appId] || []
        for (const win of windows.slice(0, 6)) {
            entries.push({ label: win.caption, icon: "window", run: function() { container.activateWindow(win) } })
        }
        entries.push({ isSeparator: true })
        entries.push({ label: windows.length > 0 ? "New Instance" : "Open", icon: "document-open", run: function() { controller.launchAppId(appId) } })
        if (opt.ShowAppActions) {
            const actions = controller.appsModel.appActions(appId)
            for (let i = 0; i < actions.length; ++i) {
                const index = i
                entries.push({ label: actions[i].name, icon: actions[i].iconName, run: function() { controller.launchAppAction(appId, index) } })
            }
            entries.push({ isSeparator: true })
            const pinned = controller.appsModel.isDocked(appId)
            entries.push({ label: pinned ? "Unpin from Task Manager" : "Pin to Task Manager", icon: pinned ? "window-unpin" : "window-pin",
                           run: function() { controller.setAppPinned(appId, !pinned) } })
            if (controller.canShowAppDetails()) {
                entries.push({ label: "App Details", icon: "help-about", run: function() { controller.showAppDetails(appId) } })
            }
        }
        return entries
    }

    function openWindowMenu(win, x, y) {
        const entries = [
            { label: win.minimized ? "Restore" : "Minimize", icon: "window-minimize", run: function() { if (win) { win.minimized = !win.minimized } } },
            { label: "Keep Above Others", icon: "window-keep-above", checked: win.keepAbove, run: function() { if (win) { win.keepAbove = !win.keepAbove } } },
            { label: "On All Desktops", icon: "window-pin", checked: win.onAllDesktops, run: function() { if (win) { win.onAllDesktops = !win.onAllDesktops } } },
            { isSeparator: true }
        ]
        const desktops = KWinComponents.Workspace.desktops || []
        for (let i = 0; i < desktops.length && desktops.length > 1; ++i) {
            const desktop = desktops[i]
            if (win.onAllDesktops || win.desktops.indexOf(desktop) < 0) {
                entries.push({ label: "Move to " + desktop.name, icon: "transform-move", run: function() { if (win && desktop) { win.desktops = [desktop] } } })
            }
        }
        const screens = KWinComponents.Workspace.screens || []
        for (let i = 0; i < screens.length && screens.length > 1; ++i) {
            const screen = screens[i]
            if (screen !== win.output) {
                entries.push({ label: "Move to Screen " + screen.name, icon: "video-display", run: function() { if (win && screen) { KWinComponents.Workspace.sendClientToScreen(win, screen) } } })
            }
        }
        entries.push({ isSeparator: true })
        if (win.closeable) {
            entries.push({ label: "Close", icon: "window-close", run: function() { if (win) { win.closeWindow() } } })
        }
        sceneMenu.open(x, y, entries)
    }

    // =========================================================================
    // INPUT
    // =========================================================================
    Timer {
        id: overviewWheelCooldown
        interval: container.opt.OverviewWheelCooldownMs
    }

    Timer {
        id: overviewWheelResetTimer
        interval: 160
        onTriggered: container.overviewWheelAccum = 0
    }

    function handleBackdropClicked() {
        if (opt.BackdropClickAction === 0) {
            controller.deactivate()
        } else if (opt.BackdropClickAction === 1) {
            if (container.searching) {
                controller.searchText = ""
            } else if (appGridStage && appGridStage.openFolderId !== "") {
                appGridStage.closeFolder()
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

    function openCurrentSearchResult(newInstance) {
        if (searching && controller.searchModel.count > 0) {
            openSearchResult(Math.max(0, searchResultsList.currentIndex), newInstance)
            return true
        }
        return false
    }

    function selectSearchResult(step) {
        searchResultsList.currentIndex = Math.max(0, Math.min(controller.searchModel.count - 1, searchResultsList.currentIndex + step))
    }

    function handleOverviewDesktopWheel(wheel) {
        if (!container.isRealPrimaryScreen || !opt.OverviewWheelSwitchDesktop || controller.appsMode || container.appsProgress >= 0.05 || container.searching) {
            return
        }
        wheel.accepted = true
        if (overviewWheelCooldown.running) {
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
            const step = (container.overviewWheelAccum < 0 ? 1 : -1) * (opt.InvertOverviewWheel ? -1 : 1)
            container.overviewWheelAccum = 0
            if (overviewWheelCooldown.interval > 0) {
                overviewWheelCooldown.restart()
            }
            container.switchDesktopBy(step)
        }
    }

    // =========================================================================
    // PROGRESS OF THE TRANSITIONS
    // =========================================================================

    // Smooth single-scene Overview opening/closing progress (0 = desktop, 1 = Overview)
    property real ovFactor: controller.gestureInProgress
                            ? controller.partialActivationFactor
                            : (controller.overviewActive ? 1.0 : 0.0)
    Behavior on ovFactor {
        enabled: container.mainDuration > 0
        NumberAnimation {
            duration: controller.gestureInProgress ? 16 : container.mainDuration
            easing.type: controller.gestureInProgress ? Easing.Linear : container.mainEasing
        }
    }

    // Smooth single-scene transition factor: 0.0 = Overview, 1.0 = App Grid
    // Tracks 3-finger swipe in real time when appsGestureInProgress is true!
    property real appsProgress: controller.appsGestureInProgress ? controller.appsFactor : (controller.appsMode ? 1.0 : 0.0)
    Behavior on appsProgress {
        enabled: container.appsDuration > 0
        NumberAnimation {
            duration: controller.appsGestureInProgress ? 16 : container.appsDuration
            easing.type: controller.appsGestureInProgress ? Easing.Linear : container.mainEasing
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
        enabled: container.quickDuration > 0 && controller.overviewActive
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
        refreshWindows()
    }

    Connections {
        target: controller
        function onOverviewActiveChanged() {
            if (controller.overviewActive && container.isRealPrimaryScreen) {
                container.forceActiveFocus()
            } else {
                sceneMenu.close()
            }
        }
        function onAppsModeChanged() {
            sceneMenu.close()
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
        function onDesktopsChanged() {
            // Removing the current desktop is not always announced as a switch
            container.currentDesktop = container.getScreenDesktop()
        }
        function onWindowAdded() {
            Qt.callLater(container.refreshWindows)
        }
        function onWindowRemoved() {
            sceneMenu.close() // it may be about that window
            Qt.callLater(container.refreshWindows)
        }
    }

    function isMetaNumber(event) {
        return (event.modifiers & Qt.MetaModifier) && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
               && event.key >= Qt.Key_1 && event.key <= Qt.Key_9
    }

    Keys.onShortcutOverride: function(event) {
        if (isRealPrimaryScreen && (event.key === Qt.Key_Escape || isMetaNumber(event))) {
            event.accepted = true
        }
    }

    Keys.onPressed: function(event) {
        if (!isRealPrimaryScreen || !primaryLayer) {
            return
        }
        if (sceneMenu.isOpen) {
            sceneMenu.handleKey(event)
            return
        }
        event.accepted = (isMetaNumber(event) && controller.handleMetaNumberKey(event.key - Qt.Key_0))
                         || (event.key === Qt.Key_Escape && handleEscape())
                         || (searching ? handleSearchKey(event) : handleNavigationKey(event))
                         || handleTyping(event)
    }

    function handleEscape() {
        if (appGridStage.openFolderId !== "") {
            appGridStage.closeFolder()
            return true
        }
        return controller.handleEscapeKey()
    }

    function handleSearchKey(event) {
        switch (event.key) {
        case Qt.Key_Return:
        case Qt.Key_Enter:
            return openCurrentSearchResult(Boolean(event.modifiers & Qt.ControlModifier))
        case Qt.Key_Down:
        case Qt.Key_Tab:
            selectSearchResult(1)
            return true
        case Qt.Key_Up:
        case Qt.Key_Backtab:
            selectSearchResult(-1)
            return true
        case Qt.Key_PageDown:
            selectSearchResult(6)
            return true
        case Qt.Key_PageUp:
            selectSearchResult(-6)
            return true
        }
        return false
    }

    function handleNavigationKey(event) {
        if (folderTitleInput && folderTitleInput.activeFocus) {
            return false
        }
        if (controller.appsMode) {
            return appGridStage.handleKey(event)
        }
        if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
            switchDesktopBy(event.key === Qt.Key_PageDown ? 1 : -1)
            return true
        }
        return opt.KeyboardNavigation && primaryLayer.windowCarousel.handleKey(event)
    }

    // Type anywhere in Overview or App Grid to immediately search
    function handleTyping(event) {
        if (searchBarPosition === 3 || searchInput.activeFocus) {
            return false
        }
        if (event.key === Qt.Key_Backspace && controller.searchText.length > 0) {
            editSearchText(controller.searchText.slice(0, -1))
            return true
        }
        const printable = event.text.length > 0 && event.text >= " " && event.text !== "\u007f"
        if (printable && (opt.TypeToSearch || searchBarPosition === 2)
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            editSearchText(controller.searchText + event.text)
            return true
        }
        return false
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
        readonly property real screenScale: (container.targetScreen && container.targetScreen.scale > 0)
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
        blurEnabled: controller.blurEnabled
        blurMax: 48
        blur: controller.blurStrength * container.ovFactor
        brightness: ((container.isDarkScheme ? -0.14 : 0.06) + container.opt.BackgroundBrightnessPct / 100.0) * container.ovFactor
        saturation: (0.08 + container.opt.BackgroundSaturationPct / 100.0) * container.ovFactor
    }

    // Flat, uniform system-palette ambient glass scrim (avoids 8-bit gradient banding)
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(container.tintColor, Math.min(1.0, (container.isDarkScheme ? 0.30 : 0.24) * container.opt.BackgroundTintPct / 100.0) * container.ovFactor)
    }

    // Click empty backdrop according to configured BackdropClickAction
    MouseArea {
        anchors.fill: parent
        onClicked: container.handleBackdropClicked()
        onWheel: function(wheel) { container.handleOverviewDesktopWheel(wheel) }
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
            active: crossScreenDragPreview.visible && crossScreenDragPreview.draggedWindow !== null
            sourceComponent: KWinComponents.WindowThumbnail {
                anchors.fill: parent
                wId: crossScreenDragPreview.draggedWindow ? crossScreenDragPreview.draggedWindow.internalId : ""
            }
        }
    }

    Connections {
        target: effect
        ignoreUnknownSignals: true

        function onItemDraggedOutOfScreen(item, screens) {
            const win = (item && item.Drag && item.Drag.active) ? item.Drag.source : null
            let found = false
            for (let i = 0; screens && i < screens.length; ++i) {
                found = found || screens[i] === container.targetScreen
            }
            if (!win || !found || win.output === container.targetScreen) {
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
    Loader {
        id: secondaryLoader
        anchors.fill: parent
        z: 10
        active: !container.isRealPrimaryScreen
        sourceComponent: SecondaryLayer {
            container: sceneRoot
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

    SceneMenu {
        id: sceneMenu
        container: sceneRoot
    }
}
