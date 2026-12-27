#pragma once

#include <KConfigGroup>
#include <QList>
#include <QtGlobal>

#include <algorithm>
#include <iterator>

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

enum PanelClickAction {
    PanelClickOpen = 0, // leave the overview and open what was clicked
    PanelClickLeave = 1,
    PanelClickNothing = 2,
};

enum MetaAction {
    MetaOpensOverview = 0,
    MetaOpensAppGrid = 1,
};

enum AnimationMode {
    AnimationFollowSystem = 0,
    AnimationCustom = 1,
};

enum BlurMode {
    BlurFollowKWin = 0,
    BlurCustom = 1,
    BlurOff = 2,
};

enum AnimationCurve {
    CurveStandard = 0,
    CurveSnappy = 1,
    CurveSoft = 2,
    CurveGentle = 3,
    CurveLinear = 4,
};

enum OverviewStyle {
    StyleGlass = 0,
    StyleWallpaperCards = 1, // every desktop is a card with its wallpaper, as in GNOME
};

enum WindowMiddleClickAction {
    MiddleClickNothing = 0,
    MiddleClickClose = 1,
    MiddleClickMinimize = 2,
};

enum RunningAppClickAction {
    RunningAppSwitch = 0,
    RunningAppNewInstance = 1,
};

enum WebSearchEngine {
    WebSearchOff = 0,
    WebSearchDuckDuckGo = 1,
    WebSearchGoogle = 2,
    WebSearchBing = 3,
    WebSearchStartpage = 4,
    WebSearchBrave = 5,
};

inline constexpr int kSystemColor = -1; // color options: follow the color scheme, otherwise 0xRRGGBB

enum EdgeAction {
    EdgeNothing = 0,
    EdgeOverview = 1,
    EdgeAppGrid = 2,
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

    int workspaceLayoutMode = FollowSystemDesktopGrid;
    bool showWorkspaceStrip = true;
    int workspaceStripPosition = StripPosAuto;
    int workspaceStripAlignment = AlignCenter;
    int workspaceStripScalePct = 100;
    bool showWorkspaceLabels = true;
    bool showWorkspaceStripInApps = true;
    bool hideStripWhenSingle = false;
    bool closeOnCurrentDesktopClick = true;
    bool showAddDesktopButton = true;
    bool showRemoveDesktopButtons = true;
    bool allowDesktopRename = true;
    bool dynamicDesktops = false;

    bool showAdjacentPeeks = true;
    int adjacentPeekSizePct = 8;
    int adjacentPeekOpacityPct = 72;
    int desktopGap = 16;
    bool overviewWheelSwitchDesktop = true;
    bool invertOverviewWheel = false;
    int overviewWheelCooldownMs = 220;

    int searchBarPosition = SearchPosTop;
    int searchBarAlignment = AlignCenter;
    int searchBarWidthPct = 42;
    bool typeToSearch = true;
    bool searchShowDescriptions = true;
    bool searchHiddenApps = true;
    int searchMaxResults = 0; // applications, 0 = no limit
    int searchSectionLimit = 5; // every other kind of result
    int searchResultScalePct = 100;
    bool searchFuzzy = true;
    bool searchRankByUsage = true;
    bool searchWindows = true;
    bool searchSettings = true;
    bool searchActions = true;
    bool searchCalculator = true;
    bool searchFiles = true;
    bool searchCommands = false;
    int searchWebEngine = WebSearchOff;

    bool showWindowTitles = true;
    bool showWindowCloseButtons = true;
    bool showStageFrame = true;
    bool showMinimizedWindows = true;
    int windowHeapPadding = 12;
    int windowMaxScalePct = 100;
    int windowMiddleClickAction = MiddleClickClose;
    bool windowContextMenu = true;
    int dragWindowScalePct = 42;
    int dragWindowOpacityPct = 72;
    int backdropClickAction = BackdropExitToDesktop;

    int systemPanelsMode = TopAndDock;
    int dockClickAction = PanelClickOpen;
    int panelClickAction = PanelClickOpen; // top and side panels
    bool panelForwardOtherButtons = true;
    int panelClickCloseMs = 160;
    bool closeOnAppGridClick = true;
    bool closeOnMetaNumber = true;
    bool doubleTapMetaApps = true;
    int metaAction = MetaOpensOverview;
    int doubleTapMs = 0; // 0 = system double-click interval
    bool keyboardNavigation = true;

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
    int appLabelLines = 2;
    int appLabelScalePct = 100;
    bool invertAppGridWheel = false;
    bool appGridRememberPage = false;
    bool appGridWrapPages = false;
    int appGridWheelCooldownMs = 260;
    int dragPageDelayMs = 420;
    int dragStartDistance = 10;
    int pageDotsPosition = DotsPosAuto;
    bool hideDockedAppsInGrid = true;
    bool appGridFreePlacement = true;
    bool showSortPageContextMenu = true;
    bool showAppActions = true;
    bool showRunningIndicators = true;
    int runningAppClickAction = RunningAppSwitch;
    int appHoverScalePct = 103;

    int folderMode = FoldersDragAndMenu;
    int folderPopupPosition = FolderPosCenter;
    int folderColumns = 3;
    int folderRows = 3;
    int folderViewMode = FolderPaginated;
    int folderIconScalePct = 100;
    int folderDimPct = 36;
    int folderPreviewGrid = 2; // icons per row in the small preview
    bool folderAutoName = true;

    int edgeTop = EdgeNothing;
    int edgeTopRight = EdgeNothing;
    int edgeRight = EdgeNothing;
    int edgeBottomRight = EdgeNothing;
    int edgeBottom = EdgeNothing;
    int edgeBottomLeft = EdgeNothing;
    int edgeLeft = EdgeNothing;
    int edgeTopLeft = EdgeNothing;

    int animationMode = AnimationFollowSystem;
    int animationMs = 300;
    int animationCurve = CurveStandard;
    int desktopSwitchAnimPct = 100;
    int appGridAnimPct = 100;
    int overviewStyle = StyleGlass;
    int blurMode = BlurFollowKWin;
    int blurStrengthPct = 85;
    int backgroundTintPct = 100;
    int backgroundBrightnessPct = 0;
    int backgroundSaturationPct = 0;
    int accentColor = kSystemColor;
    int backgroundColor = kSystemColor;
    int surfaceOpacityPct = 100;
    int borderOpacityPct = 100;
    int cornerRadiusPct = 100;

    bool operator==(const OverviewConfig &other) const;
    bool operator!=(const OverviewConfig &other) const { return !(*this == other); }
};

// The schema: every option exactly once, with its kwinrc key and allowed range. Loading, saving,
// clamping, comparing, the QML "options" map and the settings page all work from these tables.
struct IntField {
    const char *key;
    int OverviewConfig::*member;
    int min;
    int max;
};
struct DoubleField {
    const char *key;
    double OverviewConfig::*member;
    double min;
    double max;
};
struct BoolField {
    const char *key;
    bool OverviewConfig::*member;
};

inline constexpr IntField kIntFields[] = {
    {"Swipe3Up", &OverviewConfig::swipe3Up, 0, 10},
    {"Swipe3Down", &OverviewConfig::swipe3Down, 0, 10},
    {"Swipe3Left", &OverviewConfig::swipe3Left, 0, 10},
    {"Swipe3Right", &OverviewConfig::swipe3Right, 0, 10},
    {"Swipe4Up", &OverviewConfig::swipe4Up, 0, 10},
    {"Swipe4Down", &OverviewConfig::swipe4Down, 0, 10},
    {"Swipe4Left", &OverviewConfig::swipe4Left, 0, 10},
    {"Swipe4Right", &OverviewConfig::swipe4Right, 0, 10},
    {"SwipeCooldownMs", &OverviewConfig::swipeCooldownMs, 0, 500},
    {"WorkspaceLayoutMode", &OverviewConfig::workspaceLayoutMode, 0, 2},
    {"WorkspaceStripPosition", &OverviewConfig::workspaceStripPosition, 0, 4},
    {"WorkspaceStripAlignment", &OverviewConfig::workspaceStripAlignment, 0, 2},
    {"WorkspaceStripScalePct", &OverviewConfig::workspaceStripScalePct, 50, 200},
    {"AdjacentPeekSizePct", &OverviewConfig::adjacentPeekSizePct, 2, 25},
    {"AdjacentPeekOpacityPct", &OverviewConfig::adjacentPeekOpacityPct, 10, 100},
    {"DesktopGap", &OverviewConfig::desktopGap, 0, 200},
    {"OverviewWheelCooldownMs", &OverviewConfig::overviewWheelCooldownMs, 0, 1000},
    {"SearchBarPosition", &OverviewConfig::searchBarPosition, 0, 3},
    {"SearchBarAlignment", &OverviewConfig::searchBarAlignment, 0, 2},
    {"SearchBarWidthPct", &OverviewConfig::searchBarWidthPct, 20, 100},
    {"SearchMaxResults", &OverviewConfig::searchMaxResults, 0, 50},
    {"SearchSectionLimit", &OverviewConfig::searchSectionLimit, 1, 20},
    {"SearchResultScalePct", &OverviewConfig::searchResultScalePct, 70, 180},
    {"SearchWebEngine", &OverviewConfig::searchWebEngine, 0, 5},
    {"WindowHeapPadding", &OverviewConfig::windowHeapPadding, 0, 80},
    {"WindowMaxScalePct", &OverviewConfig::windowMaxScalePct, 50, 400},
    {"WindowMiddleClickAction", &OverviewConfig::windowMiddleClickAction, 0, 2},
    {"DragWindowScalePct", &OverviewConfig::dragWindowScalePct, 20, 100},
    {"DragWindowOpacityPct", &OverviewConfig::dragWindowOpacityPct, 30, 100},
    {"BackdropClickAction", &OverviewConfig::backdropClickAction, 0, 2},
    {"SystemPanelsMode", &OverviewConfig::systemPanelsMode, 0, 3},
    {"DockClickAction", &OverviewConfig::dockClickAction, 0, 2},
    {"PanelClickAction", &OverviewConfig::panelClickAction, 0, 2},
    {"PanelClickCloseMs", &OverviewConfig::panelClickCloseMs, 0, 500},
    {"MetaAction", &OverviewConfig::metaAction, 0, 1},
    {"DoubleTapMs", &OverviewConfig::doubleTapMs, 0, 600},
    {"AppGridColumns", &OverviewConfig::appGridColumns, 3, 14},
    {"AppGridRows", &OverviewConfig::appGridRows, 2, 10},
    {"AppGridOrientation", &OverviewConfig::appGridOrientation, 0, 1},
    {"AppGridScrollAxis", &OverviewConfig::appGridScrollAxis, 0, 2},
    {"AppGridHAlignment", &OverviewConfig::appGridHAlignment, 0, 2},
    {"AppGridVAlignment", &OverviewConfig::appGridVAlignment, 0, 2},
    {"AppGridWidthPct", &OverviewConfig::appGridWidthPct, 40, 100},
    {"AppGridHeightPct", &OverviewConfig::appGridHeightPct, 40, 100},
    {"AppGridIconScalePct", &OverviewConfig::appGridIconScalePct, 50, 200},
    {"AppGridWheelCooldownMs", &OverviewConfig::appGridWheelCooldownMs, 0, 1000},
    {"AppHoverScalePct", &OverviewConfig::appHoverScalePct, 100, 130},
    {"AppLabelLines", &OverviewConfig::appLabelLines, 1, 3},
    {"AppLabelScalePct", &OverviewConfig::appLabelScalePct, 70, 200},
    {"DragPageDelayMs", &OverviewConfig::dragPageDelayMs, 100, 2000},
    {"DragStartDistance", &OverviewConfig::dragStartDistance, 4, 60},
    {"PageDotsPosition", &OverviewConfig::pageDotsPosition, 0, 5},
    {"RunningAppClickAction", &OverviewConfig::runningAppClickAction, 0, 1},
    {"FolderMode", &OverviewConfig::folderMode, 0, 2},
    {"FolderPopupPosition", &OverviewConfig::folderPopupPosition, 0, 1},
    {"FolderColumns", &OverviewConfig::folderColumns, 2, 8},
    {"FolderRows", &OverviewConfig::folderRows, 2, 8},
    {"FolderViewMode", &OverviewConfig::folderViewMode, 0, 1},
    {"FolderIconScalePct", &OverviewConfig::folderIconScalePct, 50, 200},
    {"FolderDimPct", &OverviewConfig::folderDimPct, 0, 100},
    {"FolderPreviewGrid", &OverviewConfig::folderPreviewGrid, 2, 3},
    {"AnimationMode", &OverviewConfig::animationMode, 0, 1},
    {"AnimationMs", &OverviewConfig::animationMs, 0, 2000},
    {"AnimationCurve", &OverviewConfig::animationCurve, 0, 4},
    {"DesktopSwitchAnimPct", &OverviewConfig::desktopSwitchAnimPct, 0, 300},
    {"AppGridAnimPct", &OverviewConfig::appGridAnimPct, 0, 300},
    {"OverviewStyle", &OverviewConfig::overviewStyle, 0, 1},
    {"BlurMode", &OverviewConfig::blurMode, 0, 2},
    {"BlurStrengthPct", &OverviewConfig::blurStrengthPct, 5, 100},
    {"BackgroundTintPct", &OverviewConfig::backgroundTintPct, 0, 350},
    {"BackgroundBrightnessPct", &OverviewConfig::backgroundBrightnessPct, -60, 60},
    {"BackgroundSaturationPct", &OverviewConfig::backgroundSaturationPct, -100, 100},
    {"AccentColor", &OverviewConfig::accentColor, kSystemColor, 0xFFFFFF},
    {"BackgroundColor", &OverviewConfig::backgroundColor, kSystemColor, 0xFFFFFF},
    {"SurfaceOpacityPct", &OverviewConfig::surfaceOpacityPct, 10, 160},
    {"BorderOpacityPct", &OverviewConfig::borderOpacityPct, 0, 300},
    {"CornerRadiusPct", &OverviewConfig::cornerRadiusPct, 0, 400},
};

inline constexpr DoubleField kDoubleFields[] = {
    {"SwipeGain", &OverviewConfig::swipeGain, 0.85, 2.50},
    {"SwipeDeadzone", &OverviewConfig::swipeDeadzone, 0.00, 0.08},
    {"SwipeCommitThreshold", &OverviewConfig::swipeCommitThreshold, 0.10, 0.45},
    {"SwipeVelocityThreshold", &OverviewConfig::swipeVelocityThreshold, 0.25, 2.50},
};

inline constexpr BoolField kBoolFields[] = {
    {"ShowWorkspaceStrip", &OverviewConfig::showWorkspaceStrip},
    {"ShowWorkspaceLabels", &OverviewConfig::showWorkspaceLabels},
    {"ShowWorkspaceStripInApps", &OverviewConfig::showWorkspaceStripInApps},
    {"HideStripWhenSingle", &OverviewConfig::hideStripWhenSingle},
    {"CloseOnCurrentDesktopClick", &OverviewConfig::closeOnCurrentDesktopClick},
    {"ShowAddDesktopButton", &OverviewConfig::showAddDesktopButton},
    {"ShowRemoveDesktopButtons", &OverviewConfig::showRemoveDesktopButtons},
    {"AllowDesktopRename", &OverviewConfig::allowDesktopRename},
    {"DynamicDesktops", &OverviewConfig::dynamicDesktops},
    {"ShowAdjacentPeeks", &OverviewConfig::showAdjacentPeeks},
    {"OverviewWheelSwitchDesktop", &OverviewConfig::overviewWheelSwitchDesktop},
    {"InvertOverviewWheel", &OverviewConfig::invertOverviewWheel},
    {"TypeToSearch", &OverviewConfig::typeToSearch},
    {"SearchShowDescriptions", &OverviewConfig::searchShowDescriptions},
    {"SearchHiddenApps", &OverviewConfig::searchHiddenApps},
    {"SearchFuzzy", &OverviewConfig::searchFuzzy},
    {"SearchRankByUsage", &OverviewConfig::searchRankByUsage},
    {"SearchWindows", &OverviewConfig::searchWindows},
    {"SearchSettings", &OverviewConfig::searchSettings},
    {"SearchActions", &OverviewConfig::searchActions},
    {"SearchCalculator", &OverviewConfig::searchCalculator},
    {"SearchFiles", &OverviewConfig::searchFiles},
    {"SearchCommands", &OverviewConfig::searchCommands},
    {"WindowContextMenu", &OverviewConfig::windowContextMenu},
    {"KeyboardNavigation", &OverviewConfig::keyboardNavigation},
    {"ShowWindowTitles", &OverviewConfig::showWindowTitles},
    {"ShowWindowCloseButtons", &OverviewConfig::showWindowCloseButtons},
    {"ShowStageFrame", &OverviewConfig::showStageFrame},
    {"ShowMinimizedWindows", &OverviewConfig::showMinimizedWindows},
    {"PanelForwardOtherButtons", &OverviewConfig::panelForwardOtherButtons},
    {"CloseOnAppGridClick", &OverviewConfig::closeOnAppGridClick},
    {"CloseOnMetaNumber", &OverviewConfig::closeOnMetaNumber},
    {"DoubleTapMetaApps", &OverviewConfig::doubleTapMetaApps},
    {"ShowAppLabels", &OverviewConfig::showAppLabels},
    {"InvertAppGridWheel", &OverviewConfig::invertAppGridWheel},
    {"AppGridRememberPage", &OverviewConfig::appGridRememberPage},
    {"HideDockedAppsInGrid", &OverviewConfig::hideDockedAppsInGrid},
    {"AppGridFreePlacement", &OverviewConfig::appGridFreePlacement},
    {"ShowSortPageContextMenu", &OverviewConfig::showSortPageContextMenu},
    {"AppGridWrapPages", &OverviewConfig::appGridWrapPages},
    {"ShowAppActions", &OverviewConfig::showAppActions},
    {"ShowRunningIndicators", &OverviewConfig::showRunningIndicators},
    {"FolderAutoName", &OverviewConfig::folderAutoName},
};

// Raise when the scene files need something that an older plugin does not have. After an update KWin
// can load new scene files while the old plugin is still in memory.
inline constexpr int kSceneApiVersion = 2;

// Screen edges and corners, in KWin's ElectricBorder order (= index). They are not stored one by one:
// "BorderActivate" is the list KDE's own Screen Edges page writes for effects, so both pages always
// show the same thing. "AppGridBorderActivate" is ours.
struct EdgeField {
    const char *key;
    int OverviewConfig::*member;
};
inline constexpr EdgeField kEdgeFields[] = {
    {"EdgeTop", &OverviewConfig::edgeTop},
    {"EdgeTopRight", &OverviewConfig::edgeTopRight},
    {"EdgeRight", &OverviewConfig::edgeRight},
    {"EdgeBottomRight", &OverviewConfig::edgeBottomRight},
    {"EdgeBottom", &OverviewConfig::edgeBottom},
    {"EdgeBottomLeft", &OverviewConfig::edgeBottomLeft},
    {"EdgeLeft", &OverviewConfig::edgeLeft},
    {"EdgeTopLeft", &OverviewConfig::edgeTopLeft},
};
inline constexpr int kEdgeCount = 8;

inline bool OverviewConfig::operator==(const OverviewConfig &other) const
{
    return std::all_of(std::begin(kIntFields), std::end(kIntFields), [&](const IntField &f) { return this->*f.member == other.*f.member; })
        && std::all_of(std::begin(kEdgeFields), std::end(kEdgeFields), [&](const EdgeField &f) { return this->*f.member == other.*f.member; })
        && std::all_of(std::begin(kBoolFields), std::end(kBoolFields), [&](const BoolField &f) { return this->*f.member == other.*f.member; })
        && std::all_of(std::begin(kDoubleFields), std::end(kDoubleFields), [&](const DoubleField &f) {
               return qFuzzyCompare(1.0 + this->*f.member, 1.0 + other.*f.member);
           });
}

inline OverviewConfig clampOverviewConfig(OverviewConfig cfg)
{
    for (const IntField &f : kIntFields) {
        cfg.*f.member = qBound(f.min, cfg.*f.member, f.max);
    }
    for (const DoubleField &f : kDoubleFields) {
        cfg.*f.member = qBound(f.min, cfg.*f.member, f.max);
    }
    for (const EdgeField &f : kEdgeFields) {
        cfg.*f.member = qBound(int(EdgeNothing), cfg.*f.member, int(EdgeAppGrid));
    }
    cfg.swipeCommitThreshold = qMin(cfg.swipeCommitThreshold, cfg.swipeGain * 0.45);
    if (cfg.doubleTapMs > 0) {
        cfg.doubleTapMs = qMax(150, cfg.doubleTapMs);
    }
    return cfg;
}

inline OverviewConfig loadOverviewConfig(const KConfigGroup &group)
{
    OverviewConfig cfg;
    for (const IntField &f : kIntFields) {
        cfg.*f.member = group.readEntry(f.key, cfg.*f.member);
    }
    for (const DoubleField &f : kDoubleFields) {
        cfg.*f.member = group.readEntry(f.key, cfg.*f.member);
    }
    for (const BoolField &f : kBoolFields) {
        cfg.*f.member = group.readEntry(f.key, cfg.*f.member);
    }

    const auto readEdges = [&](const char *key, EdgeAction action) {
        const QList<int> edges = group.readEntry(key, QList<int>());
        for (int edge : edges) {
            if (edge >= 0 && edge < kEdgeCount) { // KWin uses 9 for "none"
                cfg.*kEdgeFields[edge].member = action;
            }
        }
    };
    readEdges("AppGridBorderActivate", EdgeAppGrid);
    readEdges("BorderActivate", EdgeOverview);

    // Settings written by earlier versions
    if (!group.hasKey("WorkspaceLayoutMode") && group.readEntry("WorkspaceOrientation", 0) == Vertical) {
        cfg.workspaceLayoutMode = ForceVerticalWorkspaces;
    }
    if (!group.hasKey("DockClickAction") && !group.readEntry("CloseOnDockClick", true)) {
        cfg.dockClickAction = PanelClickNothing;
        cfg.panelClickAction = PanelClickNothing;
    }
    return clampOverviewConfig(cfg);
}

inline void saveOverviewConfig(KConfigGroup &group, const OverviewConfig &rawCfg)
{
    const OverviewConfig cfg = clampOverviewConfig(rawCfg);
    for (const IntField &f : kIntFields) {
        group.writeEntry(f.key, cfg.*f.member);
    }
    for (const DoubleField &f : kDoubleFields) {
        group.writeEntry(f.key, cfg.*f.member);
    }
    for (const BoolField &f : kBoolFields) {
        group.writeEntry(f.key, cfg.*f.member);
    }
    const auto writeEdges = [&](const char *key, EdgeAction action) {
        QList<int> edges;
        for (int edge = 0; edge < kEdgeCount; ++edge) {
            if (cfg.*kEdgeFields[edge].member == action) {
                edges.append(edge);
            }
        }
        if (edges.isEmpty()) {
            group.deleteEntry(key);
        } else {
            group.writeEntry(key, edges);
        }
    };
    writeEdges("BorderActivate", EdgeOverview);
    writeEdges("AppGridBorderActivate", EdgeAppGrid);
    group.deleteEntry("WorkspaceOrientation");
    group.deleteEntry("CloseOnDockClick");
}

} // namespace OverviewConfig
