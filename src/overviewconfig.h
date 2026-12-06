#pragma once

#include <KConfigGroup>
#include <QtGlobal>

namespace OverviewConfig
{

enum SwipeAction {
    Disabled = 0,
    StageAdvance = 1,
    StageRetreat = 2,
    OverviewOpen = 3,
    OverviewClose = 4,
    OverviewToggle = 5,
    AppsOpen = 6,
    AppsClose = 7,
    AppsToggle = 8,
    NextDesktop = 9,
    PrevDesktop = 10,
};

enum WorkspaceOrientation {
    Horizontal = 0,
    Vertical = 1,
};

enum WorkspaceLayoutMode {
    FollowSystemDesktopGrid = 0,
    ForceHorizontalWorkspaces = 1,
    ForceVerticalWorkspaces = 2,
};

enum StripPosition {
    StripPosAuto = 0,
    StripPosTop = 1,
    StripPosBottom = 2,
    StripPosLeft = 3,
    StripPosRight = 4,
};

enum ElementAlignment {
    AlignCenter = 0,
    AlignStart = 1,
    AlignEnd = 2,
};

enum SearchBarPosition {
    SearchPosTop = 0,
    SearchPosBottom = 1,
    SearchPosHiddenUntilTyping = 2,
    SearchPosDisabled = 3,
};

enum PageDotsPosition {
    DotsPosAuto = 0,
    DotsPosBottom = 1,
    DotsPosTop = 2,
    DotsPosLeft = 3,
    DotsPosRight = 4,
    DotsPosHidden = 5,
};

enum FolderPopupPosition {
    FolderPosCenter = 0,
    FolderPosNearIcon = 1,
};

enum BackdropClickAction {
    BackdropExitToDesktop = 0,
    BackdropStepBack = 1,
    BackdropDisabled = 2,
};

enum AppGridScrollAxis {
    AutoScrollAxis = 0,
    HorizontalScrollAxis = 1,
    VerticalScrollAxis = 2,
};

enum FolderViewMode {
    FolderPaginated = 0,
    FolderScrollable = 1,
};

enum FolderMode {
    FoldersDragAndMenu = 0,
    FoldersMenuOnly = 1,
    FoldersDisabled = 2,
};

enum SystemPanelsMode {
    TopAndDock = 0,
    TopOnly = 1,
    DockOnly = 2,
    NoPanels = 3,
};

struct OverviewConfig {
    int swipe3Up = StageAdvance;
    int swipe3Down = StageRetreat;
    int swipe3Left = Disabled;
    int swipe3Right = Disabled;

    int swipe4Up = StageAdvance;
    int swipe4Down = StageRetreat;
    int swipe4Left = Disabled;
    int swipe4Right = Disabled;

    double swipeGain = 1.25;
    double swipeDeadzone = 0.01;
    double swipeCommitThreshold = 0.22;
    double swipeVelocityThreshold = 0.45;
    int swipeCooldownMs = 150;

    int workspaceOrientation = Horizontal;
    int workspaceLayoutMode = FollowSystemDesktopGrid;
    bool showWorkspaceStrip = true;
    int workspaceStripPosition = StripPosAuto;
    int workspaceStripAlignment = AlignCenter;
    int workspaceStripScalePct = 100;
    bool showWorkspaceLabels = true;
    bool showWorkspaceStripInApps = true;

    bool showAdjacentPeeks = true;
    int adjacentPeekSizePct = 8;
    bool overviewWheelSwitchDesktop = true;
    bool invertOverviewWheel = false;

    int searchBarPosition = SearchPosTop;
    int searchBarAlignment = AlignCenter;
    int searchBarWidthPct = 42;

    bool showWindowTitles = true;
    bool showWindowCloseButtons = true;
    bool showStageFrame = true;
    int windowHeapPadding = 12;
    int backdropClickAction = BackdropExitToDesktop;

    int systemPanelsMode = TopAndDock;
    bool closeOnDockClick = true;
    bool closeOnAppGridClick = true;
    bool closeOnMetaNumber = true;
    bool doubleTapMetaApps = true;

    int appGridColumns = 6;
    int appGridRows = 4;
    int appGridOrientation = Horizontal;
    int appGridScrollAxis = AutoScrollAxis;
    int appGridHAlignment = AlignCenter;
    int appGridVAlignment = AlignCenter;
    int appGridWidthPct = 88;
    int appGridHeightPct = 86;
    int appGridIconScalePct = 100;
    bool showAppLabels = true;
    int pageDotsPosition = DotsPosAuto;
    bool hideDockedAppsInGrid = true;
    bool appGridFreePlacement = true;
    bool showSortPageContextMenu = true;

    int folderMode = FoldersDragAndMenu;
    int folderPopupPosition = FolderPosCenter;
    int folderColumns = 3;
    int folderRows = 3;
    int folderViewMode = FolderPaginated;

    bool operator==(const OverviewConfig &other) const
    {
        return swipe3Up == other.swipe3Up
            && swipe3Down == other.swipe3Down
            && swipe3Left == other.swipe3Left
            && swipe3Right == other.swipe3Right
            && swipe4Up == other.swipe4Up
            && swipe4Down == other.swipe4Down
            && swipe4Left == other.swipe4Left
            && swipe4Right == other.swipe4Right
            && qFuzzyCompare(1.0 + swipeGain, 1.0 + other.swipeGain)
            && qFuzzyCompare(1.0 + swipeDeadzone, 1.0 + other.swipeDeadzone)
            && qFuzzyCompare(1.0 + swipeCommitThreshold, 1.0 + other.swipeCommitThreshold)
            && qFuzzyCompare(1.0 + swipeVelocityThreshold, 1.0 + other.swipeVelocityThreshold)
            && swipeCooldownMs == other.swipeCooldownMs
            && workspaceOrientation == other.workspaceOrientation
            && workspaceLayoutMode == other.workspaceLayoutMode
            && showWorkspaceStrip == other.showWorkspaceStrip
            && workspaceStripPosition == other.workspaceStripPosition
            && workspaceStripAlignment == other.workspaceStripAlignment
            && workspaceStripScalePct == other.workspaceStripScalePct
            && showWorkspaceLabels == other.showWorkspaceLabels
            && showWorkspaceStripInApps == other.showWorkspaceStripInApps
            && showAdjacentPeeks == other.showAdjacentPeeks
            && adjacentPeekSizePct == other.adjacentPeekSizePct
            && overviewWheelSwitchDesktop == other.overviewWheelSwitchDesktop
            && invertOverviewWheel == other.invertOverviewWheel
            && searchBarPosition == other.searchBarPosition
            && searchBarAlignment == other.searchBarAlignment
            && searchBarWidthPct == other.searchBarWidthPct
            && showWindowTitles == other.showWindowTitles
            && showWindowCloseButtons == other.showWindowCloseButtons
            && showStageFrame == other.showStageFrame
            && windowHeapPadding == other.windowHeapPadding
            && backdropClickAction == other.backdropClickAction
            && systemPanelsMode == other.systemPanelsMode
            && closeOnDockClick == other.closeOnDockClick
            && closeOnAppGridClick == other.closeOnAppGridClick
            && closeOnMetaNumber == other.closeOnMetaNumber
            && doubleTapMetaApps == other.doubleTapMetaApps
            && appGridColumns == other.appGridColumns
            && appGridRows == other.appGridRows
            && appGridOrientation == other.appGridOrientation
            && appGridScrollAxis == other.appGridScrollAxis
            && appGridHAlignment == other.appGridHAlignment
            && appGridVAlignment == other.appGridVAlignment
            && appGridWidthPct == other.appGridWidthPct
            && appGridHeightPct == other.appGridHeightPct
            && appGridIconScalePct == other.appGridIconScalePct
            && showAppLabels == other.showAppLabels
            && pageDotsPosition == other.pageDotsPosition
            && hideDockedAppsInGrid == other.hideDockedAppsInGrid
            && appGridFreePlacement == other.appGridFreePlacement
            && showSortPageContextMenu == other.showSortPageContextMenu
            && folderMode == other.folderMode
            && folderPopupPosition == other.folderPopupPosition
            && folderColumns == other.folderColumns
            && folderRows == other.folderRows
            && folderViewMode == other.folderViewMode;
    }

    bool operator!=(const OverviewConfig &other) const
    {
        return !(*this == other);
    }
};

inline int clampSwipeAction(int action)
{
    return qBound(static_cast<int>(Disabled), action, static_cast<int>(PrevDesktop));
}

inline OverviewConfig clampOverviewConfig(OverviewConfig cfg)
{
    cfg.swipe3Up = clampSwipeAction(cfg.swipe3Up);
    cfg.swipe3Down = clampSwipeAction(cfg.swipe3Down);
    cfg.swipe3Left = clampSwipeAction(cfg.swipe3Left);
    cfg.swipe3Right = clampSwipeAction(cfg.swipe3Right);

    cfg.swipe4Up = clampSwipeAction(cfg.swipe4Up);
    cfg.swipe4Down = clampSwipeAction(cfg.swipe4Down);
    cfg.swipe4Left = clampSwipeAction(cfg.swipe4Left);
    cfg.swipe4Right = clampSwipeAction(cfg.swipe4Right);

    cfg.swipeGain = qBound(0.85, cfg.swipeGain, 2.50);
    cfg.swipeDeadzone = qBound(0.00, cfg.swipeDeadzone, 0.08);
    cfg.swipeCommitThreshold = qBound(0.10, cfg.swipeCommitThreshold, 0.45);
    cfg.swipeCommitThreshold = qMin(cfg.swipeCommitThreshold, cfg.swipeGain * 0.45);
    cfg.swipeVelocityThreshold = qBound(0.25, cfg.swipeVelocityThreshold, 2.50);
    cfg.swipeCooldownMs = qBound(0, cfg.swipeCooldownMs, 500);

    cfg.workspaceOrientation = qBound(static_cast<int>(Horizontal), cfg.workspaceOrientation, static_cast<int>(Vertical));
    cfg.workspaceLayoutMode = qBound(static_cast<int>(FollowSystemDesktopGrid), cfg.workspaceLayoutMode, static_cast<int>(ForceVerticalWorkspaces));
    cfg.workspaceStripPosition = qBound(static_cast<int>(StripPosAuto), cfg.workspaceStripPosition, static_cast<int>(StripPosRight));
    cfg.workspaceStripAlignment = qBound(static_cast<int>(AlignCenter), cfg.workspaceStripAlignment, static_cast<int>(AlignEnd));
    cfg.workspaceStripScalePct = qBound(60, cfg.workspaceStripScalePct, 150);

    cfg.adjacentPeekSizePct = qBound(3, cfg.adjacentPeekSizePct, 18);

    cfg.searchBarPosition = qBound(static_cast<int>(SearchPosTop), cfg.searchBarPosition, static_cast<int>(SearchPosDisabled));
    cfg.searchBarAlignment = qBound(static_cast<int>(AlignCenter), cfg.searchBarAlignment, static_cast<int>(AlignEnd));
    cfg.searchBarWidthPct = qBound(25, cfg.searchBarWidthPct, 80);

    cfg.windowHeapPadding = qBound(4, cfg.windowHeapPadding, 36);
    cfg.backdropClickAction = qBound(static_cast<int>(BackdropExitToDesktop), cfg.backdropClickAction, static_cast<int>(BackdropDisabled));

    cfg.systemPanelsMode = qBound(static_cast<int>(TopAndDock), cfg.systemPanelsMode, static_cast<int>(NoPanels));
    cfg.appGridColumns = qBound(4, cfg.appGridColumns, 10);
    cfg.appGridRows = qBound(3, cfg.appGridRows, 8);
    cfg.appGridOrientation = qBound(static_cast<int>(Horizontal), cfg.appGridOrientation, static_cast<int>(Vertical));
    cfg.appGridScrollAxis = qBound(static_cast<int>(AutoScrollAxis), cfg.appGridScrollAxis, static_cast<int>(VerticalScrollAxis));
    cfg.appGridHAlignment = qBound(static_cast<int>(AlignCenter), cfg.appGridHAlignment, static_cast<int>(AlignEnd));
    cfg.appGridVAlignment = qBound(static_cast<int>(AlignCenter), cfg.appGridVAlignment, static_cast<int>(AlignEnd));
    cfg.appGridWidthPct = qBound(50, cfg.appGridWidthPct, 100);
    cfg.appGridHeightPct = qBound(50, cfg.appGridHeightPct, 100);
    cfg.appGridIconScalePct = qBound(65, cfg.appGridIconScalePct, 140);
    cfg.pageDotsPosition = qBound(static_cast<int>(DotsPosAuto), cfg.pageDotsPosition, static_cast<int>(DotsPosHidden));

    cfg.folderMode = qBound(static_cast<int>(FoldersDragAndMenu), cfg.folderMode, static_cast<int>(FoldersDisabled));
    cfg.folderPopupPosition = qBound(static_cast<int>(FolderPosCenter), cfg.folderPopupPosition, static_cast<int>(FolderPosNearIcon));
    cfg.folderColumns = qBound(2, cfg.folderColumns, 6);
    cfg.folderRows = qBound(2, cfg.folderRows, 6);
    cfg.folderViewMode = qBound(static_cast<int>(FolderPaginated), cfg.folderViewMode, static_cast<int>(FolderScrollable));
    return cfg;
}

inline OverviewConfig loadOverviewConfig(const KConfigGroup &group)
{
    OverviewConfig cfg;
    cfg.swipe3Up = group.readEntry(QStringLiteral("Swipe3Up"), cfg.swipe3Up);
    cfg.swipe3Down = group.readEntry(QStringLiteral("Swipe3Down"), cfg.swipe3Down);
    cfg.swipe3Left = group.readEntry(QStringLiteral("Swipe3Left"), cfg.swipe3Left);
    cfg.swipe3Right = group.readEntry(QStringLiteral("Swipe3Right"), cfg.swipe3Right);

    cfg.swipe4Up = group.readEntry(QStringLiteral("Swipe4Up"), cfg.swipe4Up);
    cfg.swipe4Down = group.readEntry(QStringLiteral("Swipe4Down"), cfg.swipe4Down);
    cfg.swipe4Left = group.readEntry(QStringLiteral("Swipe4Left"), cfg.swipe4Left);
    cfg.swipe4Right = group.readEntry(QStringLiteral("Swipe4Right"), cfg.swipe4Right);

    cfg.swipeGain = group.readEntry(QStringLiteral("SwipeGain"), cfg.swipeGain);
    cfg.swipeDeadzone = group.readEntry(QStringLiteral("SwipeDeadzone"), cfg.swipeDeadzone);
    cfg.swipeCommitThreshold = group.readEntry(QStringLiteral("SwipeCommitThreshold"), cfg.swipeCommitThreshold);
    cfg.swipeVelocityThreshold = group.readEntry(QStringLiteral("SwipeVelocityThreshold"), cfg.swipeVelocityThreshold);
    cfg.swipeCooldownMs = group.readEntry(QStringLiteral("SwipeCooldownMs"), cfg.swipeCooldownMs);

    cfg.workspaceOrientation = group.readEntry(QStringLiteral("WorkspaceOrientation"), cfg.workspaceOrientation);
    cfg.workspaceLayoutMode = group.hasKey(QStringLiteral("WorkspaceLayoutMode"))
        ? group.readEntry(QStringLiteral("WorkspaceLayoutMode"), cfg.workspaceLayoutMode)
        : (cfg.workspaceOrientation == Vertical ? ForceVerticalWorkspaces : FollowSystemDesktopGrid);
    cfg.showWorkspaceStrip = group.readEntry(QStringLiteral("ShowWorkspaceStrip"), cfg.showWorkspaceStrip);
    cfg.workspaceStripPosition = group.readEntry(QStringLiteral("WorkspaceStripPosition"), cfg.workspaceStripPosition);
    cfg.workspaceStripAlignment = group.readEntry(QStringLiteral("WorkspaceStripAlignment"), cfg.workspaceStripAlignment);
    cfg.workspaceStripScalePct = group.readEntry(QStringLiteral("WorkspaceStripScalePct"), cfg.workspaceStripScalePct);
    cfg.showWorkspaceLabels = group.readEntry(QStringLiteral("ShowWorkspaceLabels"), cfg.showWorkspaceLabels);
    cfg.showWorkspaceStripInApps = group.readEntry(QStringLiteral("ShowWorkspaceStripInApps"), cfg.showWorkspaceStripInApps);

    cfg.showAdjacentPeeks = group.readEntry(QStringLiteral("ShowAdjacentPeeks"), cfg.showAdjacentPeeks);
    cfg.adjacentPeekSizePct = group.readEntry(QStringLiteral("AdjacentPeekSizePct"), cfg.adjacentPeekSizePct);
    cfg.overviewWheelSwitchDesktop = group.readEntry(QStringLiteral("OverviewWheelSwitchDesktop"), cfg.overviewWheelSwitchDesktop);
    cfg.invertOverviewWheel = group.readEntry(QStringLiteral("InvertOverviewWheel"), cfg.invertOverviewWheel);

    cfg.searchBarPosition = group.readEntry(QStringLiteral("SearchBarPosition"), cfg.searchBarPosition);
    cfg.searchBarAlignment = group.readEntry(QStringLiteral("SearchBarAlignment"), cfg.searchBarAlignment);
    cfg.searchBarWidthPct = group.readEntry(QStringLiteral("SearchBarWidthPct"), cfg.searchBarWidthPct);

    cfg.showWindowTitles = group.readEntry(QStringLiteral("ShowWindowTitles"), cfg.showWindowTitles);
    cfg.showWindowCloseButtons = group.readEntry(QStringLiteral("ShowWindowCloseButtons"), cfg.showWindowCloseButtons);
    cfg.showStageFrame = group.readEntry(QStringLiteral("ShowStageFrame"), cfg.showStageFrame);
    cfg.windowHeapPadding = group.readEntry(QStringLiteral("WindowHeapPadding"), cfg.windowHeapPadding);
    cfg.backdropClickAction = group.readEntry(QStringLiteral("BackdropClickAction"), cfg.backdropClickAction);

    cfg.systemPanelsMode = group.readEntry(QStringLiteral("SystemPanelsMode"), cfg.systemPanelsMode);
    cfg.closeOnDockClick = group.readEntry(QStringLiteral("CloseOnDockClick"), cfg.closeOnDockClick);
    cfg.closeOnAppGridClick = group.readEntry(QStringLiteral("CloseOnAppGridClick"), cfg.closeOnAppGridClick);
    cfg.closeOnMetaNumber = group.readEntry(QStringLiteral("CloseOnMetaNumber"), cfg.closeOnMetaNumber);
    cfg.doubleTapMetaApps = group.readEntry(QStringLiteral("DoubleTapMetaApps"), cfg.doubleTapMetaApps);

    cfg.appGridColumns = group.readEntry(QStringLiteral("AppGridColumns"), cfg.appGridColumns);
    cfg.appGridRows = group.readEntry(QStringLiteral("AppGridRows"), cfg.appGridRows);
    cfg.appGridOrientation = group.readEntry(QStringLiteral("AppGridOrientation"), cfg.appGridOrientation);
    cfg.appGridScrollAxis = group.readEntry(QStringLiteral("AppGridScrollAxis"), cfg.appGridScrollAxis);
    cfg.appGridHAlignment = group.readEntry(QStringLiteral("AppGridHAlignment"), cfg.appGridHAlignment);
    cfg.appGridVAlignment = group.readEntry(QStringLiteral("AppGridVAlignment"), cfg.appGridVAlignment);
    cfg.appGridWidthPct = group.readEntry(QStringLiteral("AppGridWidthPct"), cfg.appGridWidthPct);
    cfg.appGridHeightPct = group.readEntry(QStringLiteral("AppGridHeightPct"), cfg.appGridHeightPct);
    cfg.appGridIconScalePct = group.readEntry(QStringLiteral("AppGridIconScalePct"), cfg.appGridIconScalePct);
    cfg.showAppLabels = group.readEntry(QStringLiteral("ShowAppLabels"), cfg.showAppLabels);
    cfg.pageDotsPosition = group.readEntry(QStringLiteral("PageDotsPosition"), cfg.pageDotsPosition);
    cfg.hideDockedAppsInGrid = group.readEntry(QStringLiteral("HideDockedAppsInGrid"), cfg.hideDockedAppsInGrid);
    cfg.appGridFreePlacement = group.readEntry(QStringLiteral("AppGridFreePlacement"), cfg.appGridFreePlacement);
    cfg.showSortPageContextMenu = group.readEntry(QStringLiteral("ShowSortPageContextMenu"), cfg.showSortPageContextMenu);

    cfg.folderMode = group.readEntry(QStringLiteral("FolderMode"), cfg.folderMode);
    cfg.folderPopupPosition = group.readEntry(QStringLiteral("FolderPopupPosition"), cfg.folderPopupPosition);
    cfg.folderColumns = group.readEntry(QStringLiteral("FolderColumns"), cfg.folderColumns);
    cfg.folderRows = group.readEntry(QStringLiteral("FolderRows"), cfg.folderRows);
    cfg.folderViewMode = group.readEntry(QStringLiteral("FolderViewMode"), cfg.folderViewMode);

    return clampOverviewConfig(cfg);
}

inline void saveOverviewConfig(KConfigGroup &group, const OverviewConfig &rawCfg)
{
    const OverviewConfig cfg = clampOverviewConfig(rawCfg);

    group.writeEntry(QStringLiteral("Swipe3Up"), cfg.swipe3Up);
    group.writeEntry(QStringLiteral("Swipe3Down"), cfg.swipe3Down);
    group.writeEntry(QStringLiteral("Swipe3Left"), cfg.swipe3Left);
    group.writeEntry(QStringLiteral("Swipe3Right"), cfg.swipe3Right);

    group.writeEntry(QStringLiteral("Swipe4Up"), cfg.swipe4Up);
    group.writeEntry(QStringLiteral("Swipe4Down"), cfg.swipe4Down);
    group.writeEntry(QStringLiteral("Swipe4Left"), cfg.swipe4Left);
    group.writeEntry(QStringLiteral("Swipe4Right"), cfg.swipe4Right);

    group.writeEntry(QStringLiteral("SwipeGain"), cfg.swipeGain);
    group.writeEntry(QStringLiteral("SwipeDeadzone"), cfg.swipeDeadzone);
    group.writeEntry(QStringLiteral("SwipeCommitThreshold"), cfg.swipeCommitThreshold);
    group.writeEntry(QStringLiteral("SwipeVelocityThreshold"), cfg.swipeVelocityThreshold);
    group.writeEntry(QStringLiteral("SwipeCooldownMs"), cfg.swipeCooldownMs);

    group.writeEntry(QStringLiteral("WorkspaceOrientation"), cfg.workspaceOrientation);
    group.writeEntry(QStringLiteral("WorkspaceLayoutMode"), cfg.workspaceLayoutMode);
    group.writeEntry(QStringLiteral("ShowWorkspaceStrip"), cfg.showWorkspaceStrip);
    group.writeEntry(QStringLiteral("WorkspaceStripPosition"), cfg.workspaceStripPosition);
    group.writeEntry(QStringLiteral("WorkspaceStripAlignment"), cfg.workspaceStripAlignment);
    group.writeEntry(QStringLiteral("WorkspaceStripScalePct"), cfg.workspaceStripScalePct);
    group.writeEntry(QStringLiteral("ShowWorkspaceLabels"), cfg.showWorkspaceLabels);
    group.writeEntry(QStringLiteral("ShowWorkspaceStripInApps"), cfg.showWorkspaceStripInApps);

    group.writeEntry(QStringLiteral("ShowAdjacentPeeks"), cfg.showAdjacentPeeks);
    group.writeEntry(QStringLiteral("AdjacentPeekSizePct"), cfg.adjacentPeekSizePct);
    group.writeEntry(QStringLiteral("OverviewWheelSwitchDesktop"), cfg.overviewWheelSwitchDesktop);
    group.writeEntry(QStringLiteral("InvertOverviewWheel"), cfg.invertOverviewWheel);

    group.writeEntry(QStringLiteral("SearchBarPosition"), cfg.searchBarPosition);
    group.writeEntry(QStringLiteral("SearchBarAlignment"), cfg.searchBarAlignment);
    group.writeEntry(QStringLiteral("SearchBarWidthPct"), cfg.searchBarWidthPct);

    group.writeEntry(QStringLiteral("ShowWindowTitles"), cfg.showWindowTitles);
    group.writeEntry(QStringLiteral("ShowWindowCloseButtons"), cfg.showWindowCloseButtons);
    group.writeEntry(QStringLiteral("ShowStageFrame"), cfg.showStageFrame);
    group.writeEntry(QStringLiteral("WindowHeapPadding"), cfg.windowHeapPadding);
    group.writeEntry(QStringLiteral("BackdropClickAction"), cfg.backdropClickAction);

    group.writeEntry(QStringLiteral("SystemPanelsMode"), cfg.systemPanelsMode);
    group.writeEntry(QStringLiteral("CloseOnDockClick"), cfg.closeOnDockClick);
    group.writeEntry(QStringLiteral("CloseOnAppGridClick"), cfg.closeOnAppGridClick);
    group.writeEntry(QStringLiteral("CloseOnMetaNumber"), cfg.closeOnMetaNumber);
    group.writeEntry(QStringLiteral("DoubleTapMetaApps"), cfg.doubleTapMetaApps);

    group.writeEntry(QStringLiteral("AppGridColumns"), cfg.appGridColumns);
    group.writeEntry(QStringLiteral("AppGridRows"), cfg.appGridRows);
    group.writeEntry(QStringLiteral("AppGridOrientation"), cfg.appGridOrientation);
    group.writeEntry(QStringLiteral("AppGridScrollAxis"), cfg.appGridScrollAxis);
    group.writeEntry(QStringLiteral("AppGridHAlignment"), cfg.appGridHAlignment);
    group.writeEntry(QStringLiteral("AppGridVAlignment"), cfg.appGridVAlignment);
    group.writeEntry(QStringLiteral("AppGridWidthPct"), cfg.appGridWidthPct);
    group.writeEntry(QStringLiteral("AppGridHeightPct"), cfg.appGridHeightPct);
    group.writeEntry(QStringLiteral("AppGridIconScalePct"), cfg.appGridIconScalePct);
    group.writeEntry(QStringLiteral("ShowAppLabels"), cfg.showAppLabels);
    group.writeEntry(QStringLiteral("PageDotsPosition"), cfg.pageDotsPosition);
    group.writeEntry(QStringLiteral("HideDockedAppsInGrid"), cfg.hideDockedAppsInGrid);
    group.writeEntry(QStringLiteral("AppGridFreePlacement"), cfg.appGridFreePlacement);
    group.writeEntry(QStringLiteral("ShowSortPageContextMenu"), cfg.showSortPageContextMenu);

    group.writeEntry(QStringLiteral("FolderMode"), cfg.folderMode);
    group.writeEntry(QStringLiteral("FolderPopupPosition"), cfg.folderPopupPosition);
    group.writeEntry(QStringLiteral("FolderColumns"), cfg.folderColumns);
    group.writeEntry(QStringLiteral("FolderRows"), cfg.folderRows);
    group.writeEntry(QStringLiteral("FolderViewMode"), cfg.folderViewMode);
}

} // namespace OverviewConfig
