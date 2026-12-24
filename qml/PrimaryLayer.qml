import QtQuick
import org.kde.kirigami as Kirigami

// Everything that exists only on the primary screen. Loaded on demand, see OverviewScene.qml.
Item {
    id: primaryLayer

    // Scene context
    required property var container
    readonly property var controller: container.controller
    readonly property Item layerRoot: primaryLayer
    property alias searchPill: searchPill
    property alias workspaceStrip: workspaceStrip
    property alias searchInput: searchPill.searchInput
    property alias searchResultsList: searchPanel.searchResultsList
    property alias appGridStage: appGridStage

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
    SearchPill {
        id: searchPill
        container: layerRoot.container
        primaryLayer: layerRoot
    }

    // B. Virtual Workspaces Strip (True 2D Rows x Columns on Top/Bottom/Left/Right)
    WorkspaceStrip {
        id: workspaceStrip
        container: layerRoot.container
        primaryLayer: layerRoot
    }

    // C. Unified Overview Group (both persistent desktop WindowHeaps AND primaryWindowsLayer
    // share this exact parent transform so ExpoCell::mapRectToItem cancels the transform
    // completely (T^-1 * T = I) and windows NEVER get stuck shrunk when returning from App Grid!)
    WindowCarousel {
        id: overviewContentGroup
        container: layerRoot.container
        primaryLayer: layerRoot
    }

    Connections {
        target: overviewContentGroup
        function onDragActiveChanged() {
            if (primaryLayer.controller.windowDragActive !== undefined) {
                primaryLayer.controller.windowDragActive = overviewContentGroup.dragActive
            }
        }
    }

    // D. Paginated App Grid (surges smoothly UP inside the exact same GPU scene!)
    AppGrid {
        id: appGridStage
        container: layerRoot.container
        primaryLayer: layerRoot
    }

    // E. Instant Frosted Search Results (tracks searchPill & workspace strip cleanly on all edges!)
    SearchResultsPanel {
        id: searchPanel
        container: layerRoot.container
        primaryLayer: layerRoot
    }

    // F. Real System Plasma Panels & Dock (configurable via SystemPanelsMode)
    SystemPanels {
        id: systemPanelsLayer
        container: layerRoot.container
    }
}
