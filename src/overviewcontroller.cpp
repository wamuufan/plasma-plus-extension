#include "overviewcontroller.h"
#include "brand.h"

#include <KConfigGroup>
#include <KSharedConfig>
#include <KShell>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDateTime>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStyleHints>

static int directionIndex(int dir)
{
    switch (dir) {
    case OverviewController::DirUp:
        return 0;
    case OverviewController::DirDown:
        return 1;
    case OverviewController::DirLeft:
        return 2;
    case OverviewController::DirRight:
        return 3;
    default:
        return -1;
    }
}

OverviewController::OverviewController(QObject *parent)
    : QObject(parent)
    , m_appsModel(new AppListModel(this))
    , m_searchModel(new SearchModel(m_appsModel, this))
    , m_shutdownTimer(new QTimer(this))
    , m_swipeEndTimer(new QTimer(this))
    , m_panelClicker(new PanelClicker(this))
{
    m_shutdownTimer->setSingleShot(true);
    connect(m_shutdownTimer, &QTimer::timeout, this, &OverviewController::realDeactivate);

    // Safety watchdog if finger release happens without a cancel or activation event
    m_swipeEndTimer->setSingleShot(true);
    m_swipeEndTimer->setInterval(380);
    connect(m_swipeEndTimer, &QTimer::timeout, this, [this]() {
        if (m_swipeTarget != SwipeTarget::None
            && (!m_lastProgressEventTimer.isValid() || m_lastProgressEventTimer.elapsed() >= 380)) {
            finishSwipe(false);
        }
    });

    // Settings first: the model paginates the saved layout with the configured grid size
    loadSystemSettings();
    m_appsModel->reload();

    QDBusConnection::sessionBus().connect(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/plasmashell"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("globalShortcutPressed"),
        this,
        SLOT(handlePlasmaGlobalShortcutPressed(QString,QString,qlonglong)));

    QDBusConnection::sessionBus().connect(
        QString(),
        QStringLiteral("/PlasmaPlus"),
        QStringLiteral("org.plasmaplus.Config"),
        QStringLiteral("ReloadRequested"),
        this,
        SLOT(reloadConfiguration()));

    // Sent by KDE's settings pages (screen edges, virtual desktops, blur...) after they saved kwinrc
    QDBusConnection::sessionBus().connect(
        QString(),
        QStringLiteral("/KWin"),
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("reloadConfig"),
        this,
        SLOT(loadSystemSettings()));

    QDBusConnection::sessionBus().connect(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/ksmserver"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("globalShortcutPressed"),
        this,
        SLOT(handleKsmserverGlobalShortcutPressed(QString,QString,qlonglong)));

    QDBusConnection::sessionBus().connect(
        QString(),
        QStringLiteral("/ScreenSaver"),
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("ActiveChanged"),
        this,
        SLOT(handleScreenSaverActiveChanged(bool)));

    QDBusConnection::sessionBus().connect(
        QString(),
        QStringLiteral("/ScreenSaver"),
        QStringLiteral("org.kde.screensaver"),
        QStringLiteral("AboutToLock"),
        this,
        SLOT(handleScreenSaverAboutToLock()));

    QDBusMessage getActiveMsg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("/ScreenSaver"),
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("GetActive"));
    QDBusPendingCallWatcher *lockStateWatcher = new QDBusPendingCallWatcher(
        QDBusConnection::sessionBus().asyncCall(getActiveMsg), this);
    connect(lockStateWatcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        watcher->deleteLater();
        QDBusPendingReply<bool> reply = *watcher;
        if (reply.isValid() && reply.value()) {
            handleScreenSaverActiveChanged(true);
        }
    });
}

OverviewController::~OverviewController() = default;

int OverviewController::configuredSwipeAction(int fingers, int dir) const
{
    if (fingers == 3) {
        switch (dir) {
        case DirUp:
            return m_cfg.swipe3Up;
        case DirDown:
            return m_cfg.swipe3Down;
        case DirLeft:
            return m_cfg.swipe3Left;
        case DirRight:
            return m_cfg.swipe3Right;
        default:
            return OverviewConfig::Disabled;
        }
    }
    if (fingers == 4) {
        switch (dir) {
        case DirUp:
            return m_cfg.swipe4Up;
        case DirDown:
            return m_cfg.swipe4Down;
        case DirLeft:
            return m_cfg.swipe4Left;
        case DirRight:
            return m_cfg.swipe4Right;
        default:
            return OverviewConfig::Disabled;
        }
    }
    return OverviewConfig::Disabled;
}

// Changes whenever one of the config files read by loadSystemSettings() is written
QString OverviewController::configFilesStamp()
{
    QString stamp;
    for (const QString &name : {QStringLiteral("kwinrc"), QStringLiteral("kdeglobals")}) {
        const QStringList paths = QStandardPaths::locateAll(QStandardPaths::GenericConfigLocation, name);
        for (const QString &path : paths) {
            const QFileInfo info(path);
            stamp += path + QLatin1Char(':') + QString::number(info.lastModified().toMSecsSinceEpoch())
                + QLatin1Char(':') + QString::number(info.size()) + QLatin1Char('\n');
        }
    }
    return stamp;
}

void OverviewController::loadSystemSettings()
{
    m_configStamp = configFilesStamp();
    auto kwinCfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
    kwinCfg->reparseConfiguration();
    const KConfigGroup windowsGroup = kwinCfg->group(QStringLiteral("Windows"));
    const KConfigGroup pluginsGroup = kwinCfg->group(QStringLiteral("Plugins"));
    const KConfigGroup blurGroup = kwinCfg->group(QStringLiteral("Effect-blur"));
    KConfigGroup overviewGroup = kwinCfg->group(QString::fromLatin1(PlasmaPlusBrand::kEffectConfigGroup));

    const OverviewConfig::OverviewConfig newCfg = OverviewConfig::loadOverviewConfig(overviewGroup);
    auto kdeCfg = KSharedConfig::openConfig(QStringLiteral("kdeglobals"));
    kdeCfg->reparseConfiguration();
    const KConfigGroup kdeGroup = kdeCfg->group(QStringLiteral("KDE"));
    const double animFactor = kdeGroup.readEntry(QStringLiteral("AnimationDurationFactor"), 1.0);
    const int newDuration = (newCfg.animationMode == OverviewConfig::AnimationCustom)
        ? newCfg.animationMs
        : ((animFactor <= 0.0) ? 0 : qMax(0, qRound(300.0 * animFactor)));
    if (m_animationDuration != newDuration) {
        m_animationDuration = newDuration;
        Q_EMIT animationDurationChanged();
    }

    const bool newWrap = windowsGroup.readEntry(QStringLiteral("RollOverDesktops"), false);
    bool layoutDirty = false;
    if (m_wrapAroundDesktops != newWrap) {
        m_wrapAroundDesktops = newWrap;
        layoutDirty = true;
    }

    // Clean up legacy shortcut sync keys without calling KGlobalAccel
    bool cleanedLegacyKeys = false;
    if (overviewGroup.hasKey(QStringLiteral("ApplyQuickShortcuts"))) {
        overviewGroup.deleteEntry(QStringLiteral("ApplyQuickShortcuts"));
        cleanedLegacyKeys = true;
    }
    if (overviewGroup.hasKey(QStringLiteral("RestoreStockShortcuts"))) {
        overviewGroup.deleteEntry(QStringLiteral("RestoreStockShortcuts"));
        cleanedLegacyKeys = true;
    }
    if (cleanedLegacyKeys) {
        kwinCfg->sync();
    }

    const bool customBlur = newCfg.blurMode == OverviewConfig::BlurCustom;
    const bool blurOn = newCfg.blurMode != OverviewConfig::BlurOff
        && (customBlur || pluginsGroup.readEntry(QStringLiteral("blurEnabled"), true));
    const int rawStrength = qBound(1, blurGroup.readEntry(QStringLiteral("BlurStrength"), 12), 15);
    const qreal normalizedBlur = customBlur ? newCfg.blurStrengthPct / 100.0 : 0.20 + (static_cast<qreal>(rawStrength - 1) / 14.0) * 0.80;

    if (m_blurEnabled != blurOn || !qFuzzyCompare(m_blurStrength, normalizedBlur)) {
        m_blurEnabled = blurOn;
        m_blurStrength = normalizedBlur;
        Q_EMIT blurSettingsChanged();
    }

    if (m_options.isEmpty() || m_cfg != newCfg) {
        m_cfg = newCfg;
        for (const auto &f : OverviewConfig::kIntFields) {
            m_options.insert(QString::fromLatin1(f.key), m_cfg.*f.member);
        }
        for (const auto &f : OverviewConfig::kEdgeFields) {
            m_options.insert(QString::fromLatin1(f.key), m_cfg.*f.member);
        }
        for (const auto &f : OverviewConfig::kDoubleFields) {
            m_options.insert(QString::fromLatin1(f.key), m_cfg.*f.member);
        }
        for (const auto &f : OverviewConfig::kBoolFields) {
            m_options.insert(QString::fromLatin1(f.key), m_cfg.*f.member);
        }
        ++m_gestureConfigRevision;
        Q_EMIT configChanged();
        layoutDirty = true;
    }
    if (layoutDirty) {
        Q_EMIT desktopLayoutChanged();
    }

    QVariantList touchEdges;
    const QList<int> rawTouchEdges = overviewGroup.readEntry("TouchBorderActivate", QList<int>());
    for (int edge : rawTouchEdges) {
        if (edge >= 0 && edge < OverviewConfig::kEdgeCount) {
            touchEdges.append(edge);
        }
    }
    if (m_touchEdges != touchEdges) {
        m_touchEdges = touchEdges;
        Q_EMIT touchEdgesChanged();
    }

    m_searchModel->setConfig(m_cfg);
    m_appsModel->setSearchOptions({.maxResults = m_cfg.searchMaxResults,
                                   .includeHidden = m_cfg.searchHiddenApps,
                                   .fuzzy = m_cfg.searchFuzzy,
                                   .rankByUsage = m_cfg.searchRankByUsage});
    m_appsModel->setGridOptions({.hideDockedApps = m_cfg.hideDockedAppsInGrid,
                                 .maxItemsPerPage = m_cfg.appGridColumns * m_cfg.appGridRows,
                                 .freePlacement = m_cfg.appGridFreePlacement,
                                 .foldersDisabled = m_cfg.folderMode == OverviewConfig::FoldersDisabled,
                                 .autoNameFolders = m_cfg.folderAutoName});

    if (m_cfg.doubleTapMs > 0) {
        m_doubleTapThresholdMs = m_cfg.doubleTapMs;
    } else if (auto *hints = QGuiApplication::styleHints()) {
        m_doubleTapThresholdMs = qBound(240, hints->mouseDoubleClickInterval(), 420);
    }
}

void OverviewController::reloadConfiguration()
{
    loadSystemSettings();
    m_appsModel->reloadAsync(true); // the settings page may have reset the layout
}

void OverviewController::setOverviewFactor(qreal factor)
{
    const qreal clamped = qBound<qreal>(0.0, factor, 1.0);
    if (qFuzzyCompare(m_overviewFactor, clamped)) {
        return;
    }
    m_overviewFactor = clamped;
    Q_EMIT partialActivationFactorChanged();
    Q_EMIT overviewFactorChanged();
}

void OverviewController::setAppsFactor(qreal factor)
{
    const qreal clamped = qBound<qreal>(0.0, factor, 1.0);
    if (qFuzzyCompare(m_appsFactor, clamped)) {
        return;
    }
    m_appsFactor = clamped;
    Q_EMIT appsFactorChanged();
}

void OverviewController::setFolderOpen(bool open)
{
    if (m_folderOpen == open) {
        return;
    }
    m_folderOpen = open;
    Q_EMIT folderOpenChanged();
}

void OverviewController::setGestureFlags(bool overviewGesturing, bool appsGesturing)
{
    if (m_overviewGestureInProgress != overviewGesturing) {
        m_overviewGestureInProgress = overviewGesturing;
        Q_EMIT gestureInProgressChanged();
    }
    if (m_appsGestureInProgress != appsGesturing) {
        m_appsGestureInProgress = appsGesturing;
        Q_EMIT appsGestureInProgressChanged();
    }
}

void OverviewController::setDesktopGesture(bool inProgress, qreal offset)
{
    const qreal clamped = qBound<qreal>(-1.0, offset, 1.0);
    if (m_desktopGestureInProgress == inProgress && qFuzzyCompare(1.0 + m_desktopGestureOffset, 1.0 + clamped)) {
        return;
    }
    m_desktopGestureInProgress = inProgress;
    m_desktopGestureOffset = clamped;
    Q_EMIT desktopGestureChanged();
}

void OverviewController::setCarouselAnimating(bool animating)
{
    if (m_carouselAnimating == animating) {
        return;
    }
    m_carouselAnimating = animating;
    Q_EMIT carouselAnimatingChanged();
}

void OverviewController::setWindowDragActive(bool active)
{
    if (m_windowDragActive == active) {
        return;
    }
    m_windowDragActive = active;
    Q_EMIT windowDragActiveChanged();
}

void OverviewController::setHostDesktopCount(int count)
{
    const int normalized = qMax(1, count);
    if (m_hostDesktopCount == normalized) {
        return;
    }
    m_hostDesktopCount = normalized;
    Q_EMIT desktopLayoutChanged();
}

void OverviewController::setHostDesktopGridWidth(int width)
{
    const int normalized = qMax(1, width);
    if (m_hostDesktopGridWidth == normalized) {
        return;
    }
    m_hostDesktopGridWidth = normalized;
    Q_EMIT desktopLayoutChanged();
}

void OverviewController::setHostDesktopGridHeight(int height)
{
    const int normalized = qMax(1, height);
    if (m_hostDesktopGridHeight == normalized) {
        return;
    }
    m_hostDesktopGridHeight = normalized;
    Q_EMIT desktopLayoutChanged();
}

void OverviewController::setHostCurrentDesktopIndex(int index)
{
    const int normalized = qMax(0, index);
    if (m_hostCurrentDesktopIndex == normalized) {
        return;
    }
    m_hostCurrentDesktopIndex = normalized;
    Q_EMIT hostCurrentDesktopIndexChanged();
}

void OverviewController::setScreenLocked(bool locked)
{
    const bool wasLocked = screenLocked();
    if (locked) {
        m_screenLocked = true;
        dismissIfLockedOrLocking();
    } else {
        if (m_screenLocked) {
            // Lock-screen window just closed after unlock; clear D-Bus state as well
            // so a missed intra-process signal can never leave screenLocked() stuck true.
            m_dbusScreenLocked = false;
        }
        m_screenLocked = false;
    }
    if (screenLocked() != wasLocked) {
        Q_EMIT screenLockedChanged();
    }
}

int OverviewController::effectiveDesktopColumns() const
{
    switch (m_cfg.workspaceLayoutMode) {
    case OverviewConfig::ForceHorizontalWorkspaces:
        return qMax(1, m_hostDesktopCount);
    case OverviewConfig::ForceVerticalWorkspaces:
        return 1;
    case OverviewConfig::FollowSystemDesktopGrid:
    default:
        return qMax(1, m_hostDesktopGridWidth);
    }
}

int OverviewController::effectiveDesktopRows() const
{
    switch (m_cfg.workspaceLayoutMode) {
    case OverviewConfig::ForceHorizontalWorkspaces:
        return 1;
    case OverviewConfig::ForceVerticalWorkspaces:
        return qMax(1, m_hostDesktopCount);
    case OverviewConfig::FollowSystemDesktopGrid:
    default:
        return qMax(1, m_hostDesktopGridHeight);
    }
}

QPoint OverviewController::desktopGridCoordsByIndex(int index) const
{
    if (index < 0 || index >= m_hostDesktopCount) {
        return QPoint(-1, -1);
    }
    switch (m_cfg.workspaceLayoutMode) {
    case OverviewConfig::ForceHorizontalWorkspaces:
        return QPoint(index, 0);
    case OverviewConfig::ForceVerticalWorkspaces:
        return QPoint(0, index);
    case OverviewConfig::FollowSystemDesktopGrid:
    default: {
        const int cols = qMax(1, m_hostDesktopGridWidth);
        return QPoint(index % cols, index / cols);
    }
    }
}

int OverviewController::currentDesktopIndex() const
{
    return qBound(0, m_hostCurrentDesktopIndex, qMax(0, m_hostDesktopCount - 1));
}

int OverviewController::adjacentDesktopIndex(int baseIdx, int delta) const
{
    const int count = m_hostDesktopCount;
    if (baseIdx < 0 || baseIdx >= count || count <= 1 || delta == 0) {
        return -1;
    }
    int targetIdx = baseIdx + delta;
    if (m_wrapAroundDesktops) {
        targetIdx = ((targetIdx % count) + count) % count;
        return (targetIdx == baseIdx) ? -1 : targetIdx;
    }
    return (targetIdx >= 0 && targetIdx < count) ? targetIdx : -1;
}

bool OverviewController::hasAdjacentDesktop(int delta) const
{
    return adjacentDesktopIndex(currentDesktopIndex(), delta) >= 0;
}

void OverviewController::setDesktopByIndex(int targetIdx)
{
    if (targetIdx < 0 || targetIdx >= m_hostDesktopCount) {
        return;
    }
    if (currentDesktopIndex() == targetIdx) {
        return;
    }
    Q_EMIT requestSwitchDesktopIndex(targetIdx);
}

OverviewController::SwipeTarget OverviewController::resolveSwipeTarget(OverviewConfig::SwipeAction action, bool *openedAppsDirectly) const
{
    if (openedAppsDirectly) {
        *openedAppsDirectly = false;
    }

    const bool active = m_sceneVisible && m_overviewActive;
    switch (action) {
    case OverviewConfig::Disabled:
        return SwipeTarget::None;
    case OverviewConfig::StageAdvance:
        if (!active) {
            return SwipeTarget::OpenOverview;
        }
        return !m_appsMode ? SwipeTarget::OpenApps : SwipeTarget::None;
    case OverviewConfig::StageRetreat:
        if (!active) {
            return SwipeTarget::None;
        }
        return m_appsMode ? SwipeTarget::CloseApps : SwipeTarget::CloseOverview;
    case OverviewConfig::OverviewOpen:
        return !active ? SwipeTarget::OpenOverview : SwipeTarget::None;
    case OverviewConfig::OverviewClose:
        return active ? SwipeTarget::CloseOverview : SwipeTarget::None;
    case OverviewConfig::OverviewToggle:
        return !active ? SwipeTarget::OpenOverview : SwipeTarget::CloseOverview;
    case OverviewConfig::AppsOpen:
        if (!active) {
            if (openedAppsDirectly) {
                *openedAppsDirectly = true;
            }
            return SwipeTarget::OpenOverview;
        }
        return !m_appsMode ? SwipeTarget::OpenApps : SwipeTarget::None;
    case OverviewConfig::AppsClose:
        if (active && m_appsMode) {
            return m_appsOpenedDirectly ? SwipeTarget::CloseOverview : SwipeTarget::CloseApps;
        }
        return SwipeTarget::None;
    case OverviewConfig::AppsToggle:
        if (!active) {
            if (openedAppsDirectly) {
                *openedAppsDirectly = true;
            }
            return SwipeTarget::OpenOverview;
        }
        if (m_appsMode) {
            return m_appsOpenedDirectly ? SwipeTarget::CloseOverview : SwipeTarget::CloseApps;
        }
        return SwipeTarget::OpenApps;
    case OverviewConfig::NextDesktop:
        return (active && m_appsMode) ? SwipeTarget::None : SwipeTarget::NextDesktop;
    case OverviewConfig::PrevDesktop:
        return (active && m_appsMode) ? SwipeTarget::None : SwipeTarget::PrevDesktop;
    }
    return SwipeTarget::None;
}

void OverviewController::setSearchText(const QString &text)
{
    if (m_searchText == text) {
        return;
    }
    m_searchText = text;
    m_searchModel->setText(text);
    Q_EMIT searchTextChanged();
}

void OverviewController::ensureRunning()
{
    m_shutdownTimer->stop();
    if (!m_sceneVisible) {
        // Changes are announced over D-Bus; this catches files edited by hand. Parsing them every
        // time would delay the first frame.
        if (configFilesStamp() != m_configStamp) {
            loadSystemSettings();
        }
        if (!m_searchText.isEmpty()) {
            setSearchText(QString());
        }
        m_sceneVisible = true;
        Q_EMIT sceneVisibleChanged();
        locateAppsButtons();
    }
}

void OverviewController::resetSwipeTrackers()
{
    m_rawDirProgress = {0.0, 0.0, 0.0, 0.0};
    m_lastRawByDir = {0.0, 0.0, 0.0, 0.0};
    m_rawDirFingers = 0;
    m_lastProgressEventTimer.invalidate();
}

void OverviewController::notifyDesktopChanged()
{
    m_lastSwipeDir = DirInvalid;
    // If an accidental micro-vertical swipe just locked right as KWin's native horizontal
    // switcher changed desktops, abort it cleanly before it jitters Overview/App Grid.
    if ((m_swipeTarget == SwipeTarget::OpenApps
         || m_swipeTarget == SwipeTarget::CloseApps
         || m_swipeTarget == SwipeTarget::CloseOverview
         || m_swipeTarget == SwipeTarget::OpenOverview)
        && m_swipePeakMapped < 0.22) {
        m_swipeEndTimer->stop();
        finishSwipe(false);
    } else if (m_swipeTarget == SwipeTarget::None) {
        resetSwipeTrackers();
    }
}

void OverviewController::handleSwipeProgress(int fingers, int dir, qreal rawProgress)
{
    if (screenLocked()) {
        return;
    }

    const int dirIdx = directionIndex(dir);
    if (dirIdx < 0) {
        return;
    }

    const auto action = static_cast<OverviewConfig::SwipeAction>(configuredSwipeAction(fingers, dir));
    if (action == OverviewConfig::Disabled) {
        return;
    }

    // Recover automatically if KWin dropped the 0.0 cancel on a previous gesture and started a new one
    if (m_swipeTarget != SwipeTarget::None
        && (fingers != m_activeSwipeFingers || dir != m_activeSwipeDir)
        && rawProgress > 0.0001
        && rawProgress < 0.20
        && m_lastProgressEventTimer.isValid()
        && m_lastProgressEventTimer.elapsed() > 240) {
        m_swipeEndTimer->stop();
        finishSwipe(false);
    }

    if (rawProgress <= 0.0001) {
        if (m_rawDirFingers == fingers) {
            m_rawDirProgress[dirIdx] = 0.0;
            m_lastRawByDir[dirIdx] = 0.0;
        }
        if (m_swipeTarget != SwipeTarget::None) {
            if (fingers == m_activeSwipeFingers && dir == m_activeSwipeDir) {
                m_swipeEndTimer->stop();
                finishSwipe(false);
            }
        } else if (m_rawDirProgress[0] <= 0.0001
                   && m_rawDirProgress[1] <= 0.0001
                   && m_rawDirProgress[2] <= 0.0001
                   && m_rawDirProgress[3] <= 0.0001) {
            resetSwipeTrackers();
            m_swipeStartDesktopIndex = -1;
        }
        return;
    }

    if (m_swipeTarget != SwipeTarget::None && (fingers != m_activeSwipeFingers || dir != m_activeSwipeDir)) {
        return;
    }

    bool justStartedTouch = false;
    bool justLocked = false;
    qreal winningRaw = rawProgress;

    if (m_swipeTarget == SwipeTarget::None) {
        if (resolveSwipeTarget(action) == SwipeTarget::None) {
            if (m_rawDirFingers == fingers) {
                m_rawDirProgress[dirIdx] = 0.0;
                m_lastRawByDir[dirIdx] = rawProgress;
            }
            return;
        }

        const bool isVerticalCandidate = (dir == DirUp || dir == DirDown);
        if (isVerticalCandidate && m_sceneVisible && m_overviewActive && m_carouselAnimating) {
            resetSwipeTrackers();
            return;
        }

        if (m_swipeCooldownTimer.isValid()
            && m_swipeCooldownTimer.elapsed() < m_cfg.swipeCooldownMs
            && dir == m_lastSwipeDir) {
            resetSwipeTrackers();
            return;
        }

        justStartedTouch = (m_rawDirFingers != fingers)
            || (m_lastProgressEventTimer.isValid() && m_lastProgressEventTimer.elapsed() > 250)
            || (rawProgress < m_lastRawByDir[dirIdx] - 0.08);
        if (justStartedTouch) {
            m_rawDirProgress = {0.0, 0.0, 0.0, 0.0};
            m_lastRawByDir = {0.0, 0.0, 0.0, 0.0};
            m_swipeStartDesktopIndex = currentDesktopIndex();
            m_swipeLockBaseline = 0.0;
            m_swipeLastMapped = 0.0;
            m_swipePeakMapped = 0.0;
            m_swipeVelocity = 0.0;
            m_swipeSampleTimer.restart();
            m_swipeGestureDurationTimer.restart();
        }
        m_rawDirFingers = fingers;
        m_rawDirProgress[dirIdx] = rawProgress;
        m_lastRawByDir[dirIdx] = rawProgress;
        m_lastProgressEventTimer.restart();

        const auto canResolveDir = [this, fingers](int d) {
            const auto act = static_cast<OverviewConfig::SwipeAction>(configuredSwipeAction(fingers, d));
            return act != OverviewConfig::Disabled && resolveSwipeTarget(act) != SwipeTarget::None;
        };

        const qreal vMag = qMax(canResolveDir(DirUp) ? m_rawDirProgress[0] : 0.0,
                                canResolveDir(DirDown) ? m_rawDirProgress[1] : 0.0);
        const qreal hMag = qMax(canResolveDir(DirLeft) ? m_rawDirProgress[2] : 0.0,
                                canResolveDir(DirRight) ? m_rawDirProgress[3] : 0.0);
        const qreal maxMag = qMax(vMag, hMag);
        const qreal lockThreshold = qMax<qreal>(0.015, m_cfg.swipeDeadzone);
        if (maxMag < lockThreshold) {
            return;
        }

        const bool hasVertical = canResolveDir(DirUp) || canResolveDir(DirDown);
        const bool hasHorizontal = canResolveDir(DirLeft) || canResolveDir(DirRight);

        const qreal upVal = canResolveDir(DirUp) ? m_rawDirProgress[0] : -1.0;
        const qreal downVal = canResolveDir(DirDown) ? m_rawDirProgress[1] : -1.0;
        const qreal leftVal = canResolveDir(DirLeft) ? m_rawDirProgress[2] : -1.0;
        const qreal rightVal = canResolveDir(DirRight) ? m_rawDirProgress[3] : -1.0;

        const int vertDir = (upVal >= downVal) ? DirUp : DirDown;
        const int horizDir = (leftVal >= rightVal) ? DirLeft : DirRight;

        int winningDir = DirInvalid;
        if (hasVertical && hasHorizontal) {
            if (vMag >= hMag * 1.05) {
                winningDir = vertDir;
            } else if (hMag >= vMag * 1.05) {
                winningDir = horizDir;
            } else if (maxMag >= lockThreshold + 0.02) {
                winningDir = (vMag >= hMag) ? vertDir : horizDir;
            } else {
                return;
            }
        } else if (hasVertical) {
            winningDir = vertDir;
        } else if (hasHorizontal) {
            winningDir = horizDir;
        } else {
            return;
        }

        const auto winningAction = static_cast<OverviewConfig::SwipeAction>(configuredSwipeAction(fingers, winningDir));
        bool openedAppsDirectly = false;
        const SwipeTarget target = resolveSwipeTarget(winningAction, &openedAppsDirectly);
        if (target == SwipeTarget::None) {
            return;
        }

        const int winningIdx = directionIndex(winningDir);
        justLocked = true;
        winningRaw = (winningIdx >= 0) ? m_rawDirProgress[winningIdx] : rawProgress;
        m_swipeLockBaseline = qBound<qreal>(0.0, winningRaw, 0.45);

        m_swipeTarget = target;
        m_activeSwipeFingers = fingers;
        m_activeSwipeDir = winningDir;
        m_lastSwipeDir = winningDir;
        m_desktopSwipeInOverview = false;

        if (openedAppsDirectly) {
            m_appsOpenedDirectly = true;
            if (!m_appsMode) {
                m_appsMode = true;
                Q_EMIT appsModeChanged();
            }
            setAppsFactor(1.0);
        }

        switch (m_swipeTarget) {
        case SwipeTarget::OpenOverview:
            setOverviewFactor(0.0);
            setGestureFlags(true, false);
            ensureRunning();
            break;
        case SwipeTarget::CloseOverview:
            setGestureFlags(true, false);
            break;
        case SwipeTarget::OpenApps:
        case SwipeTarget::CloseApps:
            setGestureFlags(false, true);
            break;
        case SwipeTarget::NextDesktop:
        case SwipeTarget::PrevDesktop:
            if (m_swipeStartDesktopIndex < 0) {
                m_swipeStartDesktopIndex = currentDesktopIndex();
            }
            if (m_sceneVisible && m_overviewActive && !m_appsMode) {
                m_desktopSwipeInOverview = true;
                setDesktopGesture(true, 0.0);
            }
            break;
        case SwipeTarget::None:
            break;
        }
    }

    const qreal activeRaw = justLocked ? winningRaw : rawProgress;
    m_lastRawByDir[dirIdx] = rawProgress;
    m_lastProgressEventTimer.restart();

    const qreal adjustedRaw = qMax<qreal>(0.0, activeRaw - m_swipeLockBaseline);
    const qreal remainingSpan = qBound<qreal>(0.35, 1.0 - m_swipeLockBaseline, 1.0);
    const qreal effectiveGain = m_cfg.swipeGain / remainingSpan;
    const qreal mapped = qBound<qreal>(0.0, adjustedRaw * effectiveGain, 1.0);

    if (justLocked) {
        m_swipeSampleTimer.restart();
        m_swipeVelocity = 0.0;
    } else if (!justStartedTouch) {
        const qint64 dtMs = m_swipeSampleTimer.restart();
        if (dtMs > 0 && dtMs < 250) {
            const qreal instVel = (mapped - m_swipeLastMapped) / (static_cast<qreal>(dtMs) / 1000.0);
            m_swipeVelocity = m_swipeVelocity * 0.45 + instVel * 0.55;
        }
    }
    m_swipeLastMapped = mapped;
    m_swipePeakMapped = qMax(m_swipePeakMapped, mapped);

    switch (m_swipeTarget) {
    case SwipeTarget::OpenOverview:
        setOverviewFactor(mapped);
        break;
    case SwipeTarget::OpenApps:
        setAppsFactor(mapped);
        break;
    case SwipeTarget::CloseApps:
        setAppsFactor(1.0 - mapped);
        break;
    case SwipeTarget::CloseOverview:
        setOverviewFactor(1.0 - mapped);
        break;
    case SwipeTarget::NextDesktop:
        if (m_desktopSwipeInOverview) {
            if (m_swipeStartDesktopIndex >= 0 && currentDesktopIndex() != m_swipeStartDesktopIndex) {
                setDesktopGesture(false, 0.0);
            } else {
                const qreal offset = hasAdjacentDesktop(1) ? mapped : (0.18 * mapped);
                setDesktopGesture(true, offset);
            }
        }
        break;
    case SwipeTarget::PrevDesktop:
        if (m_desktopSwipeInOverview) {
            if (m_swipeStartDesktopIndex >= 0 && currentDesktopIndex() != m_swipeStartDesktopIndex) {
                setDesktopGesture(false, 0.0);
            } else {
                const qreal offset = hasAdjacentDesktop(-1) ? -mapped : (-0.18 * mapped);
                setDesktopGesture(true, offset);
            }
        }
        break;
    case SwipeTarget::None:
        break;
    }

    m_swipeEndTimer->start();
}

void OverviewController::handleSwipeActivated(int fingers, int dir)
{
    const int dirIdx = directionIndex(dir);
    if (m_swipeTarget != SwipeTarget::None) {
        if (fingers == m_activeSwipeFingers && dir == m_activeSwipeDir) {
            m_swipeEndTimer->stop();
            finishSwipe(true);
            return;
        }
        if (m_rawDirFingers == fingers && dirIdx >= 0) {
            m_rawDirProgress[dirIdx] = 0.0;
            m_lastRawByDir[dirIdx] = 0.0;
        }
        return;
    }

    if (m_rawDirFingers == fingers && dirIdx >= 0) {
        m_rawDirProgress[dirIdx] = 0.0;
        m_lastRawByDir[dirIdx] = 0.0;
    }
}

void OverviewController::handleSwipeCancelled(int fingers, int dir)
{
    const int dirIdx = directionIndex(dir);
    if (m_swipeTarget != SwipeTarget::None) {
        if (fingers == m_activeSwipeFingers && dir == m_activeSwipeDir) {
            m_swipeEndTimer->stop();
            finishSwipe(false);
            return;
        }
    }
    if (m_rawDirFingers == fingers && dirIdx >= 0) {
        m_rawDirProgress[dirIdx] = 0.0;
        m_lastRawByDir[dirIdx] = 0.0;
    }
}

void OverviewController::finishSwipe(bool forcedCommit)
{
    const SwipeTarget target = m_swipeTarget;
    const bool desktopInOverview = m_desktopSwipeInOverview;
    const int startDesktopIdx = m_swipeStartDesktopIndex;
    const bool quickFlick = m_swipeGestureDurationTimer.isValid()
                            && m_swipeGestureDurationTimer.elapsed() < 240
                            && m_swipePeakMapped >= 0.08;
    const bool reverseCancel = !forcedCommit && (m_swipeVelocity < -0.25);
    const bool commit = forcedCommit
                        || (!reverseCancel
                            && ((m_swipeLastMapped >= m_cfg.swipeCommitThreshold)
                                || (m_swipeVelocity >= m_cfg.swipeVelocityThreshold && m_swipePeakMapped >= 0.05)
                                || (quickFlick && m_swipeLastMapped >= m_swipePeakMapped * 0.75)));

    m_swipeTarget = SwipeTarget::None;
    m_activeSwipeFingers = 0;
    m_activeSwipeDir = DirInvalid;
    m_desktopSwipeInOverview = false;
    m_swipeStartDesktopIndex = -1;
    m_swipeLockBaseline = 0.0;
    resetSwipeTrackers();
    m_swipeSampleTimer.invalidate();
    m_swipeGestureDurationTimer.invalidate();
    m_swipeLastMapped = 0.0;
    m_swipePeakMapped = 0.0;
    m_swipeVelocity = 0.0;
    m_swipeCooldownTimer.restart();

    setGestureFlags(false, false);

    switch (target) {
    case SwipeTarget::OpenOverview:
        if (commit) {
            activate();
        } else {
            deactivate();
        }
        break;
    case SwipeTarget::OpenApps:
        if (commit) {
            openAppsMode();
        } else {
            closeAppsMode();
        }
        break;
    case SwipeTarget::CloseApps:
        if (commit) {
            closeAppsMode();
        } else {
            openAppsMode();
        }
        break;
    case SwipeTarget::CloseOverview:
        if (commit) {
            deactivate();
        } else {
            activate();
        }
        break;
    case SwipeTarget::NextDesktop:
    case SwipeTarget::PrevDesktop: {
        const int delta = (target == SwipeTarget::NextDesktop) ? 1 : -1;
        if (commit
            && (startDesktopIdx < 0 || currentDesktopIndex() == startDesktopIdx)
            && (!m_lastDesktopSwitchTimer.isValid()
                || m_lastDesktopSwitchTimer.elapsed() >= qMax(240, m_cfg.swipeCooldownMs))) {
            const int baseIdx = (startDesktopIdx >= 0) ? startDesktopIdx : currentDesktopIndex();
            const int targetIdx = adjacentDesktopIndex(baseIdx, delta);
            if (targetIdx >= 0) {
                setDesktopByIndex(targetIdx);
                m_lastDesktopSwitchTimer.restart();
            }
        }
        if (desktopInOverview) {
            setDesktopGesture(false, 0.0);
        }
        break;
    }
    case SwipeTarget::None:
        break;
    }
}

void OverviewController::activate()
{
    if (screenLocked()) {
        return;
    }
    m_panelClickWindow.clear();
    setFastClose(false);
    resetSwipeTrackers();
    ensureRunning();
    if (!m_overviewActive) {
        m_overviewActive = true;
        Q_EMIT overviewActiveChanged();
    }
    setOverviewFactor(1.0);
}

void OverviewController::deactivate()
{
    setWindowDragActive(false);
    m_appsOpenedDirectly = false;
    setFolderOpen(false);
    resetSwipeTrackers();
    if (m_appsMode) {
        m_appsMode = false;
        Q_EMIT appsModeChanged();
    }
    setAppsFactor(0.0);

    if (m_overviewActive) {
        m_overviewActive = false;
        Q_EMIT overviewActiveChanged();
    }
    setOverviewFactor(0.0);

    // Defer hiding SceneEffect asynchronously so QuickSceneView is never
    // destroyed synchronously inside a QML TapHandler/MouseArea callback.
    if (m_sceneVisible && !m_shutdownTimer->isActive()) {
        m_shutdownTimer->start(qMax(16, animationDuration() + 25));
    }
}

void OverviewController::forceResetState()
{
    // Synchronously clear desynchronized state when SceneEffect fails to start
    // or is stopped externally by KWin.
    m_shutdownTimer->stop();
    realDeactivate();
}

void OverviewController::setFastClose(bool fast)
{
    const int before = animationDuration();
    m_fastClose = fast;
    if (animationDuration() != before) {
        Q_EMIT animationDurationChanged();
    }
}

bool OverviewController::requestPanelClick(QObject *panelWindow, const QPointF &globalPos, int button, bool isDock, const QRectF &screenArea)
{
    const int action = isDock ? m_cfg.dockClickAction : m_cfg.panelClickAction;
    if (!panelWindow || action == OverviewConfig::PanelClickNothing || !m_sceneVisible || !m_overviewActive || screenLocked()) {
        return false;
    }
    if (action == OverviewConfig::PanelClickLeave
        || (button != Qt::LeftButton && !m_cfg.panelForwardOtherButtons)) {
        deactivate();
        return false;
    }
    if ((button == Qt::LeftButton || button == Qt::MiddleButton) && isAppsButton(panelWindow, globalPos, screenArea)) {
        // Same result as a click on the real widget, but without closing the scene, and it also works
        // when a window covers the real panel
        const bool wantsApps = button == Qt::LeftButton;
        if (m_appsMode == wantsApps) {
            deactivate();
        } else {
            toggleAppsMode();
        }
        return false;
    }
    m_panelClickFromApps = m_appsMode;
    if (panelWindow->property("hidden").toBool()) {
        revealPanel(panelWindow, globalPos, screenArea);
    }
    m_panelClicker->prepare();
    setFastClose(true);
    deactivate();
    // After deactivate(): realDeactivate() picks these up once the scene has closed
    m_panelClickWindow = panelWindow;
    m_panelClickPos = globalPos;
    m_panelClickButton = button;
    return true;
}

// Auto-hidden and window-dodging panels: bring the real one back behind the scene, so that it does
// not have to slide in for the click after the scene has closed.
void OverviewController::revealPanel(const QObject *panelWindow, const QPointF &globalPos, const QRectF &area)
{
    const QRectF panel(panelWindow->property("x").toReal(), panelWindow->property("y").toReal(),
                       panelWindow->property("width").toReal(), panelWindow->property("height").toReal());
    if (area.isEmpty() || panel.isEmpty()) {
        return;
    }

    constexpr qreal distance = 200; // KWin wants at least 44
    QPointF from = globalPos;
    QPointF to = globalPos;
    int border;
    QString borderName;
    if (panel.width() >= panel.height()) {
        const bool bottom = panel.center().y() > area.center().y();
        from.setY(bottom ? area.bottom() - 0.5 : area.top() + 0.5);
        to.setY(from.y() + (bottom ? -distance : distance));
        border = bottom ? 4 : 0;
        borderName = bottom ? QStringLiteral("Bottom") : QStringLiteral("Top");
    } else {
        const bool right = panel.center().x() > area.center().x();
        from.setX(right ? area.right() - 0.5 : area.left() + 0.5);
        to.setX(from.x() + (right ? -distance : distance));
        border = right ? 2 : 6;
        borderName = right ? QStringLiteral("Right") : QStringLiteral("Left");
    }

    // The swipe would also start an action chosen for this edge on KDE's Touchscreen page
    const auto kwinCfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
    if (kwinCfg->group(QStringLiteral("TouchEdges")).readEntry(borderName, QStringLiteral("None")) != QLatin1String("None")) {
        return;
    }
    const QStringList groups = kwinCfg->groupList();
    for (const QString &name : groups) {
        const KConfigGroup group = kwinCfg->group(name);
        const QStringList keys = group.keyList();
        for (const QString &key : keys) {
            if (key.contains(QLatin1String("TouchBorder")) && group.readEntry(key, QList<int>()).contains(border)) {
                return;
            }
        }
    }
    m_panelClicker->swipe(from, to, globalPos);
}

void OverviewController::movePointer(const QPointF &globalPos)
{
    if (!screenLocked()) {
        m_panelClicker->movePointer(globalPos);
    }
}

void OverviewController::sendPanelClick(const QPointF &globalPos, int button, const QPointF &returnPos)
{
    if (m_sceneVisible || screenLocked()) {
        return;
    }
    m_panelClickButton = button;
    m_panelClickSentTimer.start();
    m_panelClicker->click(globalPos, static_cast<Qt::MouseButton>(button), returnPos);
}

// Asks plasmashell where our widget is. Asynchronous: until the answer arrives, clicks on it are
// repeated on the real panel like any other panel click.
void OverviewController::locateAppsButtons()
{
    static const QString script = QStringLiteral(R"(
const found = [];
const all = panels();
for (const panel of all) {
    // Two panels on one edge cannot be told apart from here
    if (all.filter(other => other.screen === panel.screen && other.location === panel.location).length > 1) {
        continue;
    }
    const screen = screenGeometry(panel.screen);
    for (const widget of panel.widgets("%1")) {
        const rect = widget.geometry;
        found.push([panel.location, screen.x, screen.y, screen.width, screen.height, rect.x, rect.y, rect.width, rect.height]);
    }
}
print(JSON.stringify(found));
)").arg(QLatin1String(PlasmaPlusBrand::kPlasmoidId));
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.plasmashell"),
                                                      QStringLiteral("/PlasmaShell"),
                                                      QStringLiteral("org.kde.PlasmaShell"),
                                                      QStringLiteral("evaluateScript"));
    msg.setAutoStartService(false);
    msg << script;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        m_appsButtons.clear();
        const QDBusPendingReply<QString> reply = *call;
        if (reply.isError()) {
            return;
        }
        const QJsonArray found = QJsonDocument::fromJson(reply.value().toUtf8()).array();
        for (const QJsonValue &value : found) {
            const QJsonArray v = value.toArray();
            const auto rectAt = [&v](int i) {
                return QRectF(v.at(i).toDouble(), v.at(i + 1).toDouble(), v.at(i + 2).toDouble(), v.at(i + 3).toDouble());
            };
            m_appsButtons.append({rectAt(1), v.at(0).toString(), rectAt(5)});
        }
    });
}

bool OverviewController::isAppsButton(const QObject *panelWindow, const QPointF &globalPos, const QRectF &screenArea) const
{
    const QRectF panel(panelWindow->property("x").toReal(), panelWindow->property("y").toReal(),
                       panelWindow->property("width").toReal(), panelWindow->property("height").toReal());
    const bool horizontal = panel.width() >= panel.height();
    const QString edge = horizontal
        ? (panel.center().y() > screenArea.center().y() ? QStringLiteral("bottom") : QStringLiteral("top"))
        : (panel.center().x() > screenArea.center().x() ? QStringLiteral("right") : QStringLiteral("left"));
    const QPointF pos = globalPos - panel.topLeft();
    for (const AppsButton &button : m_appsButtons) {
        // Only along the panel: like in Plasma, its whole thickness belongs to the widget
        const bool hit = horizontal ? (pos.x() >= button.rect.left() && pos.x() <= button.rect.right())
                                    : (pos.y() >= button.rect.top() && pos.y() <= button.rect.bottom());
        if (hit && !button.rect.isEmpty() && button.edge == edge
            && (button.screen.topLeft() - screenArea.topLeft()).manhattanLength() < 2) {
            return true;
        }
    }
    return false;
}

bool OverviewController::isEchoOfPanelClick(Qt::MouseButton button, bool openedFromApps)
{
    // Our own dock widget opens App Grid (left) or Overview (middle). If that view was just closed
    // by clicking the widget, the repeated click must not open it again.
    const bool echo = m_panelClickSentTimer.isValid() && m_panelClickSentTimer.elapsed() < 1000
        && m_panelClickButton == static_cast<int>(button) && m_panelClickFromApps == openedFromApps;
    m_panelClickSentTimer.invalidate();
    return echo;
}

void OverviewController::dismissIfLockedOrLocking()
{
    m_panelClickWindow.clear();
    m_panelClicker->close();
    if (m_sceneVisible || m_overviewActive || m_appsMode || m_swipeTarget != SwipeTarget::None || m_shutdownTimer->isActive()) {
        forceResetState();
    }
}

void OverviewController::realDeactivate()
{
    setWindowDragActive(false);
    m_metaNumberTimer.invalidate();
    m_swipeEndTimer->stop();
    m_swipeTarget = SwipeTarget::None;
    m_activeSwipeFingers = 0;
    m_activeSwipeDir = DirInvalid;
    m_desktopSwipeInOverview = false;
    m_swipeStartDesktopIndex = -1;
    m_swipeLockBaseline = 0.0;
    resetSwipeTrackers();
    m_swipeSampleTimer.invalidate();
    m_swipeGestureDurationTimer.invalidate();
    setGestureFlags(false, false);
    setDesktopGesture(false, 0.0);
    if (m_carouselAnimating) {
        m_carouselAnimating = false;
        Q_EMIT carouselAnimatingChanged();
    }

    if (m_overviewActive) {
        m_overviewActive = false;
        Q_EMIT overviewActiveChanged();
    }
    if (m_appsMode) {
        m_appsMode = false;
        Q_EMIT appsModeChanged();
    }
    m_appsOpenedDirectly = false;
    setFolderOpen(false);
    setOverviewFactor(0.0);
    setAppsFactor(0.0);
    setSearchText(QString());

    if (m_sceneVisible) {
        m_sceneVisible = false;
        Q_EMIT sceneVisibleChanged();
    }
    setFastClose(false);

    if (m_panelClickWindow) {
        const QPointer<QObject> window = m_panelClickWindow;
        const QPointF pos = m_panelClickPos;
        const int button = m_panelClickButton;
        m_panelClickWindow.clear();
        // Let KWin finish handing input back to the windows first
        QTimer::singleShot(0, this, [this, window, pos, button]() {
            if (window && !m_sceneVisible && !screenLocked()) {
                Q_EMIT panelClickReady(window, pos, button);
            }
        });
    }
}

void OverviewController::holdOpening(bool hold)
{
    if (m_overviewActive && m_swipeTarget == SwipeTarget::None) {
        setOverviewFactor(hold ? 0.0 : 1.0);
    }
}

void OverviewController::handleMetaToggle(bool waiting)
{
    if (screenLocked()) {
        return;
    }
    const bool opensApps = m_cfg.metaAction == OverviewConfig::MetaOpensAppGrid;
    if (isEchoOfPanelClick(Qt::MiddleButton, opensApps)) {
        return;
    }
    const bool rapidTap = m_metaTapTimer.isValid() && m_metaTapTimer.elapsed() < m_doubleTapThresholdMs;
    m_metaTapTimer.restart();

    if (!m_sceneVisible || m_shutdownTimer->isActive() || !m_overviewActive) {
        m_appsOpenedDirectly = opensApps;
        if (m_appsMode != opensApps) {
            m_appsMode = opensApps;
            Q_EMIT appsModeChanged();
        }
        setAppsFactor(opensApps ? 1.0 : 0.0);
        activate();
    } else if (m_appsMode == opensApps && m_cfg.doubleTapMetaApps && rapidTap) {
        // The second tap goes on to the other view
        m_metaTapTimer.invalidate();
        m_appsOpenedDirectly = false;
        toggleAppsMode();
    } else if (!waiting) {
        m_metaTapTimer.invalidate();
        deactivate();
    }
}

void OverviewController::handleAppsShortcut(bool waiting)
{
    if (screenLocked()) {
        return;
    }
    if (isEchoOfPanelClick(Qt::LeftButton, true)) {
        return;
    }
    m_metaNumberTimer.invalidate();
    if (!m_sceneVisible || !m_overviewActive) {
        m_appsOpenedDirectly = true;
        if (!m_appsMode) {
            m_appsMode = true;
            Q_EMIT appsModeChanged();
        }
        setAppsFactor(1.0);
        activate();
    } else if (!waiting || !m_appsMode) {
        m_appsOpenedDirectly = false;
        toggleAppsMode();
    }
}

void OverviewController::handleScreenEdge(bool appGrid)
{
    if (screenLocked()) {
        return;
    }
    const bool open = m_sceneVisible && m_overviewActive;
    if (open && (m_appsMode || !appGrid)) {
        deactivate(); // the same edge closes it again
    } else if (open) {
        openAppsMode();
    } else {
        m_appsOpenedDirectly = appGrid;
        if (m_appsMode != appGrid) {
            m_appsMode = appGrid;
            Q_EMIT appsModeChanged();
        }
        setAppsFactor(appGrid ? 1.0 : 0.0);
        activate();
    }
}

void OverviewController::openAppsMode()
{
    if (screenLocked()) {
        return;
    }
    resetSwipeTrackers();
    if (!m_sceneVisible || !m_overviewActive) {
        if (!m_appsMode) {
            m_appsMode = true;
            Q_EMIT appsModeChanged();
        }
        setAppsFactor(1.0);
        activate();
        return;
    }
    m_appsOpenedDirectly = false;
    if (!m_appsMode) {
        m_appsMode = true;
        Q_EMIT appsModeChanged();
    }
    setAppsFactor(1.0);
}

void OverviewController::closeAppsMode()
{
    m_appsOpenedDirectly = false;
    setFolderOpen(false);
    resetSwipeTrackers();
    if (m_appsMode) {
        m_appsMode = false;
        Q_EMIT appsModeChanged();
    }
    setAppsFactor(0.0);
}

void OverviewController::toggleAppsMode()
{
    if (m_appsMode) {
        closeAppsMode();
    } else {
        openAppsMode();
    }
}

void OverviewController::leaveAfterLaunch()
{
    if (m_cfg.closeOnAppGridClick) {
        deactivate();
    } else if (!m_searchText.isEmpty()) {
        setSearchText(QString());
    }
}

void OverviewController::activateSearchResult(int row)
{
    if (!screenLocked() && m_searchModel->activate(row)) {
        leaveAfterLaunch();
    }
}

void OverviewController::launchAppId(const QString &appId)
{
    if (!screenLocked() && m_appsModel->launchAppById(appId)) {
        leaveAfterLaunch();
    }
}

void OverviewController::launchAppAction(const QString &appId, int actionIndex)
{
    if (!screenLocked() && m_appsModel->launchAction(appId, actionIndex)) {
        leaveAfterLaunch();
    }
}

void OverviewController::setAppPinned(const QString &appId, bool pinned)
{
    // Desktop IDs are file names. Anything else must not get into a script.
    static const QRegularExpression safeId(QStringLiteral("^[\\w.+@ -]+\\.desktop$"), QRegularExpression::UseUnicodePropertiesOption);
    if (!safeId.match(appId).hasMatch()) {
        return;
    }
    // The list a task manager starts with. Plasma only stores it once it has been changed.
    const QString script = QStringLiteral(R"(
const url = "applications:%1";
const pin = %2;
const types = ["org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"];
for (const type of types) {
    let done = false;
    for (const panel of panels()) {
        for (const widget of panel.widgets(type)) {
            widget.currentConfigGroup = ["General"];
            let stored = widget.readConfig("launchers", "");
            if (typeof stored !== "string") {
                stored = Array.from(stored).join(",");
            }
            let list = stored.split(",").filter(entry => entry.length > 0);
            if (list.length === 0 && widget.configKeys.indexOf("launchers") < 0) {
                list = ["applications:systemsettings.desktop", "applications:org.kde.discover.desktop",
                        "preferred://filemanager", "preferred://browser"];
            }
            const others = list.filter(entry => !entry.endsWith(url));
            if (pin && others.length === list.length) {
                list.push(url);
            } else if (!pin) {
                list = others;
            }
            widget.writeConfig("launchers", list.join(","));
            widget.reloadConfig();
            done = true;
        }
    }
    if (done) {
        break;
    }
}
)").arg(appId, pinned ? QStringLiteral("true") : QStringLiteral("false"));
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.plasmashell"),
                                                      QStringLiteral("/PlasmaShell"),
                                                      QStringLiteral("org.kde.PlasmaShell"),
                                                      QStringLiteral("evaluateScript"));
    msg.setAutoStartService(false);
    msg << script;
    QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
}

bool OverviewController::canShowAppDetails() const
{
    static const bool available = !QStandardPaths::findExecutable(QStringLiteral("plasma-discover")).isEmpty();
    return available;
}

void OverviewController::showAppDetails(const QString &appId)
{
    QString component = appId;
    if (component.endsWith(QLatin1String(".desktop"))) {
        component.chop(8);
    }
    if (!screenLocked() && m_appsModel->launchCommand(QStringLiteral("plasma-discover --application ") + KShell::quoteArg(QStringLiteral("appstream://") + component))) {
        deactivate();
    }
}

// KWin's own D-Bus interface: it also saves the change, and the call returns before KWin acts on it
static void callDesktopManager(const QString &method, const QVariantList &arguments)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"),
                                                      QStringLiteral("/VirtualDesktopManager"),
                                                      QStringLiteral("org.kde.KWin.VirtualDesktopManager"),
                                                      method);
    msg.setArguments(arguments);
    QDBusConnection::sessionBus().asyncCall(msg);
}

// KWin numbers a new desktop by the count, which gives two desktops the same name once one in the
// middle was removed. Continue the numbering of the existing names instead. Without any numbered name
// the result is empty and KWin chooses one.
static QString nameForNewDesktop(const QStringList &existingNames)
{
    static const QRegularExpression numbered(QStringLiteral("^(.*\\D)\\d+$"));
    for (auto it = existingNames.crbegin(); it != existingNames.crend(); ++it) {
        const QRegularExpressionMatch match = numbered.match(*it);
        if (!match.hasMatch()) {
            continue;
        }
        for (int number = existingNames.size() + 1;; ++number) {
            const QString name = match.captured(1) + QString::number(number);
            if (!existingNames.contains(name)) {
                return name;
            }
        }
    }
    return {};
}

void OverviewController::createDesktop(QObject *windowToMove, const QStringList &existingNames)
{
    m_windowForNewDesktop = windowToMove;
    callDesktopManager(QStringLiteral("createDesktop"),
                       {QVariant::fromValue(static_cast<uint>(m_hostDesktopCount)), nameForNewDesktop(existingNames)});
}

void OverviewController::removeDesktop(const QString &id)
{
    if (m_hostDesktopCount > 1) {
        callDesktopManager(QStringLiteral("removeDesktop"), {id});
    }
}

void OverviewController::renameDesktop(const QString &id, const QString &name)
{
    callDesktopManager(QStringLiteral("setDesktopName"), {id, name});
}

QObject *OverviewController::takeWindowForNewDesktop()
{
    QObject *window = m_windowForNewDesktop;
    m_windowForNewDesktop.clear();
    return window;
}

bool OverviewController::handleEscapeKey()
{
    if (!m_sceneVisible || !m_overviewActive) {
        return false;
    }
    if (!m_searchText.isEmpty()) {
        setSearchText(QString());
    } else if (m_folderOpen) {
        setFolderOpen(false);
    } else if (m_appsMode && !m_appsOpenedDirectly) {
        closeAppsMode();
    } else {
        deactivate();
    }
    return true;
}

bool OverviewController::handleMetaNumberKey(int number)
{
    if (number < 1 || number > 9 || !m_sceneVisible || !m_overviewActive) {
        return false;
    }
    m_metaNumberTimer.restart();
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/plasmashell"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("invokeShortcut"));
    msg << QStringLiteral("activate task manager entry %1").arg(number);
    QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
    return true;
}

void OverviewController::handlePlasmaGlobalShortcutPressed(const QString &componentUnique,
                                                             const QString &shortcutUnique,
                                                             qlonglong timestamp)
{
    Q_UNUSED(componentUnique)
    Q_UNUSED(timestamp)
    if (!m_sceneVisible || !m_overviewActive || m_shutdownTimer->isActive()) {
        return;
    }
    if (shortcutUnique.startsWith(QStringLiteral("activate task manager entry "))
        || shortcutUnique == QStringLiteral("activate next task manager entry")
        || shortcutUnique == QStringLiteral("activate previous task manager entry")) {
        m_metaNumberTimer.restart();
    }
}

void OverviewController::handleKsmserverGlobalShortcutPressed(const QString &componentUnique,
                                                                const QString &shortcutUnique,
                                                                qlonglong timestamp)
{
    Q_UNUSED(componentUnique)
    Q_UNUSED(timestamp)
    if (shortcutUnique == QStringLiteral("Lock Session")) {
        dismissIfLockedOrLocking();
    }
}

void OverviewController::handleScreenSaverAboutToLock()
{
    dismissIfLockedOrLocking();
}

void OverviewController::handleScreenSaverActiveChanged(bool active)
{
    const bool wasLocked = screenLocked();
    m_dbusScreenLocked = active;
    if (active) {
        dismissIfLockedOrLocking();
    }
    if (screenLocked() != wasLocked) {
        Q_EMIT screenLockedChanged();
    }
}

bool OverviewController::consumeTaskActivationCloseTrigger(qint64 maxElapsedMs)
{
    if (!m_metaNumberTimer.isValid() || m_metaNumberTimer.elapsed() >= maxElapsedMs) {
        return false;
    }
    m_metaNumberTimer.invalidate();
    return m_cfg.closeOnMetaNumber;
}

bool OverviewController::onWorkspaceWindowActivated(bool isMinimized)
{
    if (!m_sceneVisible || !m_overviewActive || m_shutdownTimer->isActive()) {
        return false;
    }
    return consumeTaskActivationCloseTrigger(isMinimized ? 800 : 5000);
}
