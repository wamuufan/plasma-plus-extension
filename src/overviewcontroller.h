#pragma once

#include "applistmodel.h"
#include "overviewconfig.h"
#include "panelclicker.h"
#include "searchmodel.h"

#include <QElapsedTimer>
#include <QObject>
#include <QPoint>
#include <QPointF>
#include <QPointer>
#include <QTimer>
#include <QVariantMap>

#include <array>

class OverviewController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool sceneVisible READ sceneVisible NOTIFY sceneVisibleChanged)
    Q_PROPERTY(int animationDuration READ animationDuration NOTIFY animationDurationChanged)
    Q_PROPERTY(bool blurEnabled READ blurEnabled NOTIFY blurSettingsChanged)
    Q_PROPERTY(qreal blurStrength READ blurStrength NOTIFY blurSettingsChanged)
    Q_PROPERTY(qreal partialActivationFactor READ partialActivationFactor NOTIFY partialActivationFactorChanged)
    Q_PROPERTY(bool gestureInProgress READ gestureInProgress NOTIFY gestureInProgressChanged)
    Q_PROPERTY(bool appsGestureInProgress READ appsGestureInProgress NOTIFY appsGestureInProgressChanged)
    Q_PROPERTY(bool overviewActive READ overviewActive NOTIFY overviewActiveChanged)
    Q_PROPERTY(qreal overviewFactor READ overviewFactor NOTIFY overviewFactorChanged)
    Q_PROPERTY(qreal appsFactor READ appsFactor WRITE setAppsFactor NOTIFY appsFactorChanged)
    Q_PROPERTY(bool appsMode READ appsMode NOTIFY appsModeChanged)
    Q_PROPERTY(QString searchText READ searchText WRITE setSearchText NOTIFY searchTextChanged)
    Q_PROPERTY(AppListModel *appsModel READ appsModel CONSTANT)
    Q_PROPERTY(SearchModel *searchModel READ searchModel CONSTANT)
    Q_PROPERTY(int sceneApiVersion READ sceneApiVersion CONSTANT)
    Q_PROPERTY(int effectiveDesktopColumns READ effectiveDesktopColumns NOTIFY desktopLayoutChanged)
    Q_PROPERTY(int effectiveDesktopRows READ effectiveDesktopRows NOTIFY desktopLayoutChanged)
    Q_PROPERTY(bool wrapAroundDesktops READ wrapAroundDesktops NOTIFY desktopLayoutChanged)
    // Every option from the schema by kwinrc key, e.g. options.DesktopGap. New options need no property.
    Q_PROPERTY(QVariantMap options READ options NOTIFY configChanged)
    // Edges chosen on KDE's Touchscreen page (swiping in from there opens the overview)
    Q_PROPERTY(QVariantList touchEdges READ touchEdges NOTIFY touchEdgesChanged)
    // App Grid page of the last visit; only kept for this session
    Q_PROPERTY(int lastAppGridPage MEMBER m_lastAppGridPage)
    Q_PROPERTY(bool folderOpen READ folderOpen WRITE setFolderOpen NOTIFY folderOpenChanged)
    Q_PROPERTY(bool desktopGestureInProgress READ desktopGestureInProgress NOTIFY desktopGestureChanged)
    Q_PROPERTY(qreal desktopGestureOffset READ desktopGestureOffset NOTIFY desktopGestureChanged)
    Q_PROPERTY(bool carouselAnimating READ carouselAnimating WRITE setCarouselAnimating NOTIFY carouselAnimatingChanged)
    Q_PROPERTY(bool windowDragActive READ windowDragActive WRITE setWindowDragActive NOTIFY windowDragActiveChanged)

    // KWin Workspace bridge properties (bound from QML KWinComponents.Workspace)
    Q_PROPERTY(int hostDesktopCount READ hostDesktopCount WRITE setHostDesktopCount NOTIFY desktopLayoutChanged)
    Q_PROPERTY(int hostDesktopGridWidth READ hostDesktopGridWidth WRITE setHostDesktopGridWidth NOTIFY desktopLayoutChanged)
    Q_PROPERTY(int hostDesktopGridHeight READ hostDesktopGridHeight WRITE setHostDesktopGridHeight NOTIFY desktopLayoutChanged)
    Q_PROPERTY(int hostCurrentDesktopIndex READ hostCurrentDesktopIndex WRITE setHostCurrentDesktopIndex NOTIFY hostCurrentDesktopIndexChanged)
    Q_PROPERTY(bool screenLocked READ screenLocked WRITE setScreenLocked NOTIFY screenLockedChanged)
    Q_PROPERTY(int gestureConfigRevision READ gestureConfigRevision NOTIFY configChanged)

public:
    enum SwipeDirectionCode {
        DirInvalid = 0,
        DirUp = 1,
        DirDown = 2,
        DirLeft = 3,
        DirRight = 4,
    };
    Q_ENUM(SwipeDirectionCode)

    explicit OverviewController(QObject *parent = nullptr);
    ~OverviewController() override;

    bool sceneVisible() const { return m_sceneVisible; }
    int animationDuration() const { return m_fastClose ? qMin(m_animationDuration, m_cfg.panelClickCloseMs) : m_animationDuration; }
    bool blurEnabled() const { return m_blurEnabled; }
    qreal blurStrength() const { return m_blurStrength; }
    qreal partialActivationFactor() const { return m_overviewFactor; }
    bool gestureInProgress() const { return m_overviewGestureInProgress; }
    bool appsGestureInProgress() const { return m_appsGestureInProgress; }
    bool overviewActive() const { return m_overviewActive; }
    qreal overviewFactor() const { return m_overviewFactor; }
    qreal appsFactor() const { return m_appsFactor; }
    void setAppsFactor(qreal factor);
    bool appsMode() const { return m_appsMode; }

    QString searchText() const { return m_searchText; }
    void setSearchText(const QString &text);

    AppListModel *appsModel() const { return m_appsModel; }
    SearchModel *searchModel() const { return m_searchModel; }
    int sceneApiVersion() const { return OverviewConfig::kSceneApiVersion; }

    int effectiveDesktopColumns() const;
    int effectiveDesktopRows() const;
    bool wrapAroundDesktops() const { return m_wrapAroundDesktops; }
    QVariantMap options() const { return m_options; }
    QVariantList touchEdges() const { return m_touchEdges; }
    bool folderOpen() const { return m_folderOpen; }
    void setFolderOpen(bool open);
    bool desktopGestureInProgress() const { return m_desktopGestureInProgress; }
    qreal desktopGestureOffset() const { return m_desktopGestureOffset; }
    bool carouselAnimating() const { return m_carouselAnimating; }
    void setCarouselAnimating(bool animating);
    bool windowDragActive() const { return m_windowDragActive; }
    void setWindowDragActive(bool active);

    int hostDesktopCount() const { return m_hostDesktopCount; }
    void setHostDesktopCount(int count);
    int hostDesktopGridWidth() const { return m_hostDesktopGridWidth; }
    void setHostDesktopGridWidth(int width);
    int hostDesktopGridHeight() const { return m_hostDesktopGridHeight; }
    void setHostDesktopGridHeight(int height);
    int hostCurrentDesktopIndex() const { return m_hostCurrentDesktopIndex; }
    void setHostCurrentDesktopIndex(int index);
    bool screenLocked() const { return m_screenLocked || m_dbusScreenLocked; }
    void setScreenLocked(bool locked);
    int gestureConfigRevision() const { return m_gestureConfigRevision; }

    Q_INVOKABLE void activate();
    Q_INVOKABLE void deactivate();
    Q_INVOKABLE void forceResetState();
    Q_INVOKABLE void openAppsMode();
    Q_INVOKABLE void closeAppsMode();
    Q_INVOKABLE void toggleAppsMode();
    // Opens a search result other than a window
    Q_INVOKABLE void activateSearchResult(int row);
    Q_INVOKABLE void launchAppId(const QString &appId);
    Q_INVOKABLE void launchAppAction(const QString &appId, int actionIndex);
    // Adds an application to the task manager in the panel, or removes it
    Q_INVOKABLE void setAppPinned(const QString &appId, bool pinned);
    Q_INVOKABLE bool canShowAppDetails() const;
    Q_INVOKABLE void showAppDetails(const QString &appId);
    Q_INVOKABLE QPoint desktopGridCoordsByIndex(int index) const;

    // Shortcuts, keyboard helpers & task activation
    // waiting: the scene was asked for but KWin has not shown it yet, so a repeated press must not close it
    Q_INVOKABLE void handleMetaToggle(bool waiting = false);
    Q_INVOKABLE void handleAppsShortcut(bool waiting = false);
    Q_INVOKABLE void holdOpening(bool hold);
    Q_INVOKABLE void handleScreenEdge(bool appGrid);
    Q_INVOKABLE bool handleEscapeKey();
    Q_INVOKABLE bool handleMetaNumberKey(int number);
    Q_INVOKABLE bool onWorkspaceWindowActivated(bool isMinimized);

    // Virtual desktops. All of these take effect after the current event has been handled, so they are
    // safe to call from an item that is about to disappear with its desktop.
    Q_INVOKABLE void createDesktop(QObject *windowToMove, const QStringList &existingNames);
    Q_INVOKABLE void removeDesktop(const QString &id);
    Q_INVOKABLE void renameDesktop(const QString &id, const QString &name);
    // The window passed to createDesktop(), once
    Q_INVOKABLE QObject *takeWindowForNewDesktop();

    // Panel clicks: close the scene, then repeat the click on the real panel. Our own widget is
    // handled inside the scene instead.
    // Returns true if the click will be repeated on the real panel
    Q_INVOKABLE bool requestPanelClick(QObject *panelWindow, const QPointF &globalPos, int button, bool isDock, const QRectF &screenArea);
    Q_INVOKABLE void movePointer(const QPointF &globalPos);
    Q_INVOKABLE void sendPanelClick(const QPointF &globalPos, int button, const QPointF &returnPos);

    // 8-slot touchpad swipe engine
    Q_INVOKABLE int configuredSwipeAction(int fingers, int dir) const;
    Q_INVOKABLE void notifyDesktopChanged();
    Q_INVOKABLE void handleSwipeProgress(int fingers, int dir, qreal rawProgress);
    Q_INVOKABLE void handleSwipeActivated(int fingers, int dir);
    Q_INVOKABLE void handleSwipeCancelled(int fingers, int dir);

Q_SIGNALS:
    void sceneVisibleChanged();
    void animationDurationChanged();
    void blurSettingsChanged();
    void partialActivationFactorChanged();
    void gestureInProgressChanged();
    void appsGestureInProgressChanged();
    void overviewActiveChanged();
    void overviewFactorChanged();
    void appsFactorChanged();
    void appsModeChanged();
    void searchTextChanged();
    void configChanged();
    void touchEdgesChanged();
    void desktopLayoutChanged();
    void folderOpenChanged();
    void desktopGestureChanged();
    void carouselAnimatingChanged();
    void windowDragActiveChanged();
    void hostCurrentDesktopIndexChanged();
    void screenLockedChanged();
    void requestSwitchDesktopIndex(int targetIndex);
    // The scene is gone and the panel can receive input again
    void panelClickReady(QObject *panelWindow, const QPointF &globalPos, int button);

public Q_SLOTS:
    void reloadConfiguration();
    void loadSystemSettings();

private Q_SLOTS:
    void handlePlasmaGlobalShortcutPressed(const QString &componentUnique, const QString &shortcutUnique, qlonglong timestamp);
    void handleKsmserverGlobalShortcutPressed(const QString &componentUnique, const QString &shortcutUnique, qlonglong timestamp);
    void handleScreenSaverActiveChanged(bool active);
    void handleScreenSaverAboutToLock();

private:
    enum class SwipeTarget {
        None,
        OpenOverview,
        OpenApps,
        CloseApps,
        CloseOverview,
        NextDesktop,
        PrevDesktop,
    };

    SwipeTarget resolveSwipeTarget(OverviewConfig::SwipeAction action, bool *openedAppsDirectly = nullptr) const;
    int currentDesktopIndex() const;
    int adjacentDesktopIndex(int baseIdx, int delta) const;
    bool hasAdjacentDesktop(int delta) const;
    void setDesktopByIndex(int targetIdx);
    void ensureRunning();
    void leaveAfterLaunch();
    static QString configFilesStamp();
    void setFastClose(bool fast);
    bool isEchoOfPanelClick(Qt::MouseButton button, bool openedFromApps);
    void locateAppsButtons();
    bool isAppsButton(const QObject *panelWindow, const QPointF &globalPos, const QRectF &screenArea) const;
    void realDeactivate();
    void setOverviewFactor(qreal factor);
    void setGestureFlags(bool overviewGesturing, bool appsGesturing);
    void setDesktopGesture(bool inProgress, qreal offset);
    bool consumeTaskActivationCloseTrigger(qint64 maxElapsedMs);

    void resetSwipeTrackers();
    void finishSwipe(bool forcedCommit);
    void dismissIfLockedOrLocking();

    AppListModel *m_appsModel = nullptr;
    SearchModel *m_searchModel = nullptr;
    QString m_configStamp; // state of the config files when they were last read
    QTimer *m_shutdownTimer = nullptr;
    QTimer *m_swipeEndTimer = nullptr;
    QElapsedTimer m_metaTapTimer;
    QElapsedTimer m_swipeSampleTimer;
    QElapsedTimer m_swipeGestureDurationTimer;
    QElapsedTimer m_swipeCooldownTimer;
    QElapsedTimer m_lastDesktopSwitchTimer;
    QElapsedTimer m_metaNumberTimer;

    QPointer<QObject> m_windowForNewDesktop;

    PanelClicker *m_panelClicker = nullptr;
    QPointer<QObject> m_panelClickWindow;
    QPointF m_panelClickPos;
    int m_panelClickButton = Qt::NoButton;
    bool m_panelClickFromApps = false;
    QElapsedTimer m_panelClickSentTimer;
    // Our own panel widget, as plasmashell last reported it
    struct AppsButton {
        QRectF screen;
        QString edge;
        QRectF rect; // inside the panel window
    };
    QList<AppsButton> m_appsButtons;
    void revealPanel(const QObject *panelWindow, const QPointF &globalPos, const QRectF &area);
    bool m_fastClose = false;

    OverviewConfig::OverviewConfig m_cfg;
    QVariantMap m_options;
    QVariantList m_touchEdges;
    int m_lastAppGridPage = 0;

    int m_animationDuration = 300;
    int m_doubleTapThresholdMs = 340;
    bool m_blurEnabled = true;
    qreal m_blurStrength = 0.85;
    bool m_wrapAroundDesktops = false;
    int m_gestureConfigRevision = 0;

    int m_hostDesktopCount = 1;
    int m_hostDesktopGridWidth = 1;
    int m_hostDesktopGridHeight = 1;
    int m_hostCurrentDesktopIndex = 0;
    bool m_screenLocked = false;
    bool m_dbusScreenLocked = false;

    bool m_sceneVisible = false;
    bool m_overviewActive = false;
    bool m_appsMode = false;
    bool m_folderOpen = false;
    bool m_appsOpenedDirectly = false;
    bool m_overviewGestureInProgress = false;
    bool m_appsGestureInProgress = false;
    bool m_desktopGestureInProgress = false;
    bool m_carouselAnimating = false;
    bool m_windowDragActive = false;
    qreal m_overviewFactor = 0.0;
    qreal m_appsFactor = 0.0;
    qreal m_desktopGestureOffset = 0.0;

    SwipeTarget m_swipeTarget = SwipeTarget::None;
    int m_activeSwipeFingers = 0;
    int m_activeSwipeDir = DirInvalid;
    bool m_desktopSwipeInOverview = false;
    std::array<qreal, 4> m_rawDirProgress = {0.0, 0.0, 0.0, 0.0};
    std::array<qreal, 4> m_lastRawByDir = {0.0, 0.0, 0.0, 0.0};
    int m_rawDirFingers = 0;
    int m_swipeStartDesktopIndex = -1;
    QElapsedTimer m_lastProgressEventTimer;
    qreal m_swipeLockBaseline = 0.0;
    int m_lastSwipeDir = DirInvalid;
    qreal m_swipeLastMapped = 0.0;
    qreal m_swipePeakMapped = 0.0;
    qreal m_swipeVelocity = 0.0;

    QString m_searchText;
};
