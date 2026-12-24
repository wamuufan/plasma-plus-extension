#include "overviewsettingswidget.h"
#include "brand.h"

#include <KConfigGroup>
#include <KGlobalAccel>
#include <KSharedConfig>
#include <QCheckBox>
#include <QComboBox>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCall>
#include <QDBusReply>
#include <QDir>
#include <QDoubleSpinBox>
#include <QFile>
#include <QFileInfo>
#include <QFormLayout>
#include <QFrame>
#include <QGroupBox>
#include <QHBoxLayout>
#include <QKeySequence>
#include <QLabel>
#include <QProcess>
#include <QPushButton>
#include <QScrollArea>
#include <QSettings>
#include <QSpinBox>
#include <QStandardPaths>
#include <QTabWidget>
#include <QVBoxLayout>
#include <QtMath>
#include <array>
#include <filesystem>
#include <system_error>

struct KdeKeySequence {
    std::array<int, 4> keys{0, 0, 0, 0};
};
Q_DECLARE_METATYPE(KdeKeySequence)
Q_DECLARE_METATYPE(QList<KdeKeySequence>)

inline QDBusArgument &operator<<(QDBusArgument &arg, const KdeKeySequence &seq)
{
    arg.beginStructure();
    arg.beginArray(QMetaType::Int);
    for (int i = 0; i < 4; ++i) {
        arg << seq.keys[i];
    }
    arg.endArray();
    arg.endStructure();
    return arg;
}

inline const QDBusArgument &operator>>(const QDBusArgument &arg, KdeKeySequence &seq)
{
    seq.keys = {0, 0, 0, 0};
    arg.beginStructure();
    arg.beginArray();
    int idx = 0;
    while (!arg.atEnd()) {
        int val = 0;
        arg >> val;
        if (idx < 4) {
            seq.keys[idx++] = val;
        }
    }
    arg.endArray();
    arg.endStructure();
    return arg;
}

namespace {

void ensureKdeKeySequenceDBusTypes()
{
    static const bool registered = []() {
        qDBusRegisterMetaType<KdeKeySequence>();
        qDBusRegisterMetaType<QList<KdeKeySequence>>();
        return true;
    }();
    Q_UNUSED(registered);
}

KdeKeySequence toKdeKeySequence(const QKeySequence &seq)
{
    KdeKeySequence out;
    const int count = qMin(seq.count(), 4);
    for (int i = 0; i < count; ++i) {
        out.keys[i] = seq[i].toCombined();
    }
    return out;
}

QKeySequence fromKdeKeySequence(const KdeKeySequence &seq)
{
    return QKeySequence(seq.keys[0], seq.keys[1], seq.keys[2], seq.keys[3]);
}

QList<QKeySequence> queryKGlobalAccelShortcutKeys(const QStringList &actionId, bool *ok = nullptr)
{
    ensureKdeKeySequenceDBusTypes();
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/kglobalaccel"),
        QStringLiteral("org.kde.KGlobalAccel"),
        QStringLiteral("shortcutKeys"));
    msg << actionId;
    QDBusReply<QList<KdeKeySequence>> reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
    if (!reply.isValid()) {
        if (ok) {
            *ok = false;
        }
        return {};
    }
    if (ok) {
        *ok = true;
    }
    QList<QKeySequence> result;
    const QList<KdeKeySequence> rawList = reply.value();
    result.reserve(rawList.size());
    for (const KdeKeySequence &raw : rawList) {
        const QKeySequence ks = fromKdeKeySequence(raw);
        if (!ks.isEmpty()) {
            result.append(ks);
        }
    }
    return result;
}

bool setKGlobalAccelForeignShortcutKeys(const QStringList &actionId, const QList<QKeySequence> &keys)
{
    ensureKdeKeySequenceDBusTypes();
    QList<KdeKeySequence> rawList;
    rawList.reserve(keys.size());
    for (const QKeySequence &ks : keys) {
        if (!ks.isEmpty()) {
            rawList.append(toKdeKeySequence(ks));
        }
    }
    if (!keys.isEmpty()) {
        QDBusMessage regMsg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.kglobalaccel"),
            QStringLiteral("/kglobalaccel"),
            QStringLiteral("org.kde.KGlobalAccel"),
            QStringLiteral("doRegister"));
        regMsg << actionId;
        QDBusConnection::sessionBus().call(regMsg, QDBus::Block, 5000);
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/kglobalaccel"),
        QStringLiteral("org.kde.KGlobalAccel"),
        QStringLiteral("setForeignShortcutKeys"));
    msg << actionId << QVariant::fromValue(rawList);
    QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
    return reply.type() == QDBusMessage::ReplyMessage;
}

QStringList keySequencesToStrings(const QList<QKeySequence> &keys)
{
    QStringList out;
    out.reserve(keys.size());
    for (const QKeySequence &ks : keys) {
        if (!ks.isEmpty()) {
            out.append(ks.toString(QKeySequence::PortableText));
        }
    }
    return out;
}

QList<QKeySequence> keySequencesFromStrings(const QStringList &strs)
{
    QList<QKeySequence> out;
    out.reserve(strs.size());
    for (const QString &s : strs) {
        if (s.isEmpty() || s == QLatin1String("none")) {
            continue;
        }
        const QKeySequence ks = QKeySequence::fromString(s, QKeySequence::PortableText);
        if (!ks.isEmpty()) {
            out.append(ks);
        }
    }
    return out;
}

QList<QKeySequence> readShortcutsFromConfigFile(const QString &filePath, const QString &groupName, const QString &actionKey)
{
    if (!QFileInfo::exists(filePath)) {
        return {};
    }
    auto cfg = KSharedConfig::openConfig(filePath, KConfig::SimpleConfig);
    const KConfigGroup grp = cfg->group(groupName);
    const QString raw = grp.readEntry(actionKey, QString());
    if (raw.isEmpty()) {
        return {};
    }
    const QString active = raw.section(QLatin1Char(','), 0, 0);
    return keySequencesFromStrings(active.split(QLatin1Char('\t'), Qt::SkipEmptyParts));
}

QString userConfigDir()
{
    const QString cfg = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    return cfg.isEmpty() ? (QDir::homePath() + QStringLiteral("/.config")) : cfg;
}

QString backupDirPath()
{
    return QDir::homePath() + QLatin1String(PlasmaPlusBrand::kBackupRelDir);
}

bool isKWinRegistered()
{
    auto *iface = QDBusConnection::sessionBus().interface();
    return iface && iface->isServiceRegistered(QStringLiteral("org.kde.KWin"));
}

void emitPlasmaPlusReloadSignal()
{
    QDBusMessage sig = QDBusMessage::createSignal(
        QStringLiteral("/PlasmaPlus"),
        QStringLiteral("org.plasmaplus.Config"),
        QStringLiteral("ReloadRequested"));
    QDBusConnection::sessionBus().send(sig);
}

void callKWinEffectsMethod(const QString &method, const QString &effectId, bool sync = false)
{
    if (!isKWinRegistered()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"),
        method);
    msg << effectId;
    if (sync) {
        QDBusConnection::sessionBus().call(msg, QDBus::Block, 2000);
    } else {
        QDBusConnection::sessionBus().asyncCall(msg);
    }
}

void callKWinReconfigure(bool sync = false)
{
    if (!isKWinRegistered()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/KWin"),
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("reconfigure"));
    if (sync) {
        QDBusConnection::sessionBus().call(msg, QDBus::Block, 2000);
    } else {
        QDBusConnection::sessionBus().asyncCall(msg);
    }
}

} // namespace

OverviewSettingsWidget::OverviewSettingsWidget(QWidget *parent)
    : QWidget(parent)
{
    auto *rootLayout = new QVBoxLayout(this);

    // Quick System Integration banner (above tabs so setup/backup is immediately accessible)
    auto *integrationGroup = new QGroupBox(QStringLiteral("Quick System Integration"), this);
    auto *integrationLayout = new QVBoxLayout(integrationGroup);

    m_integrationStatusLabel = new QLabel(integrationGroup);
    m_integrationStatusLabel->setObjectName(QStringLiteral("integrationStatusLabel"));
    m_integrationStatusLabel->setWordWrap(true);
    integrationLayout->addWidget(m_integrationStatusLabel);

    auto *btnRow = new QHBoxLayout();
    m_applyQuickSetupBtn = new QPushButton(
        QStringLiteral("Apply Recommended Setup (Enable + Bind Meta + Disable Conflicting Effects)"),
        integrationGroup);
    m_applyQuickSetupBtn->setObjectName(QStringLiteral("applyQuickSetupButton"));
    m_restoreStockBtn = new QPushButton(
        QStringLiteral("Restore Backed-Up KDE Defaults"),
        integrationGroup);
    m_restoreStockBtn->setObjectName(QStringLiteral("restoreStockDefaultsButton"));
    btnRow->addWidget(m_applyQuickSetupBtn);
    btnRow->addWidget(m_restoreStockBtn);
    btnRow->addStretch(1);
    integrationLayout->addLayout(btnRow);

    rootLayout->addWidget(integrationGroup);

    auto *tabs = new QTabWidget(this);
    rootLayout->addWidget(tabs);

    auto makeScrollTab = [tabs](const QString &title, QWidget **outContent) -> QVBoxLayout * {
        auto *scroll = new QScrollArea(tabs);
        scroll->setWidgetResizable(true);
        scroll->setFrameShape(QFrame::NoFrame);
        auto *content = new QWidget(scroll);
        auto *layout = new QVBoxLayout(content);
        scroll->setWidget(content);
        tabs->addTab(scroll, title);
        *outContent = content;
        return layout;
    };

    // Tab 1: Touchpad Gestures
    QWidget *gesturesContent = nullptr;
    auto *gesturesLayout = makeScrollTab(QStringLiteral("Touchpad Gestures"), &gesturesContent);

    auto *swipeGroup = new QGroupBox(QStringLiteral("Swipe actions"), gesturesContent);
    auto *slotsForm = new QFormLayout(swipeGroup);

    m_swipe3Up = createActionCombo(swipeGroup);
    m_swipe3Down = createActionCombo(swipeGroup);
    m_swipe3Left = createActionCombo(swipeGroup);
    m_swipe3Right = createActionCombo(swipeGroup);
    m_swipe4Up = createActionCombo(swipeGroup);
    m_swipe4Down = createActionCombo(swipeGroup);
    m_swipe4Left = createActionCombo(swipeGroup);
    m_swipe4Right = createActionCombo(swipeGroup);

    slotsForm->addRow(QStringLiteral("3-finger swipe up:"), m_swipe3Up);
    slotsForm->addRow(QStringLiteral("3-finger swipe down:"), m_swipe3Down);
    slotsForm->addRow(QStringLiteral("3-finger swipe left:"), m_swipe3Left);
    slotsForm->addRow(QStringLiteral("3-finger swipe right:"), m_swipe3Right);
    slotsForm->addRow(QStringLiteral("4-finger swipe up:"), m_swipe4Up);
    slotsForm->addRow(QStringLiteral("4-finger swipe down:"), m_swipe4Down);
    slotsForm->addRow(QStringLiteral("4-finger swipe left:"), m_swipe4Left);
    slotsForm->addRow(QStringLiteral("4-finger swipe right:"), m_swipe4Right);
    gesturesLayout->addWidget(swipeGroup);

    auto *feelGroup = new QGroupBox(QStringLiteral("Gesture feel"), gesturesContent);
    auto *feelForm = new QFormLayout(feelGroup);

    m_swipeGain = new QDoubleSpinBox(feelGroup);
    m_swipeGain->setRange(0.85, 2.50);
    m_swipeGain->setSingleStep(0.05);
    m_swipeGain->setDecimals(2);

    m_swipeDeadzonePct = new QSpinBox(feelGroup);
    m_swipeDeadzonePct->setRange(0, 8);
    m_swipeDeadzonePct->setSingleStep(1);
    m_swipeDeadzonePct->setSuffix(QStringLiteral("%"));

    m_swipeCommitPct = new QSpinBox(feelGroup);
    m_swipeCommitPct->setRange(10, 45);
    m_swipeCommitPct->setSingleStep(1);
    m_swipeCommitPct->setSuffix(QStringLiteral("%"));

    m_swipeVelocity = new QDoubleSpinBox(feelGroup);
    m_swipeVelocity->setRange(0.25, 2.50);
    m_swipeVelocity->setSingleStep(0.05);
    m_swipeVelocity->setDecimals(2);

    m_swipeCooldownMs = new QSpinBox(feelGroup);
    m_swipeCooldownMs->setRange(0, 500);
    m_swipeCooldownMs->setSingleStep(10);
    m_swipeCooldownMs->setSuffix(QStringLiteral(" ms"));

    feelForm->addRow(QStringLiteral("Sensitivity:"), m_swipeGain);
    feelForm->addRow(QStringLiteral("Dead zone:"), m_swipeDeadzonePct);
    feelForm->addRow(QStringLiteral("Commit distance:"), m_swipeCommitPct);
    feelForm->addRow(QStringLiteral("Flick velocity:"), m_swipeVelocity);
    feelForm->addRow(QStringLiteral("Cooldown:"), m_swipeCooldownMs);
    gesturesLayout->addWidget(feelGroup);

    auto *fourFingerNote = new QLabel(
        QStringLiteral("KWin natively switches virtual desktops on 3/4-finger horizontal swipes (both on Desktop and in Overview). Keep Left/Right set to Disabled unless you want to override them."),
        gesturesContent);
    fourFingerNote->setWordWrap(true);
    gesturesLayout->addWidget(fourFingerNote);
    gesturesLayout->addStretch(1);

    // Tab 2: Workspaces & Strip
    QWidget *workspacesContent = nullptr;
    auto *workspacesLayout = makeScrollTab(QStringLiteral("Workspaces & Strip"), &workspacesContent);

    auto *desktopLayoutGroup = new QGroupBox(QStringLiteral("Virtual Desktop Layout"), workspacesContent);
    auto *desktopLayoutForm = new QFormLayout(desktopLayoutGroup);

    m_workspaceLayoutMode = new QComboBox(desktopLayoutGroup);
    m_workspaceLayoutMode->addItem(
        QStringLiteral("Follow KDE Virtual Desktops grid (Rows × Columns)"),
        OverviewConfig::FollowSystemDesktopGrid);
    m_workspaceLayoutMode->addItem(
        QStringLiteral("Force horizontal row"),
        OverviewConfig::ForceHorizontalWorkspaces);
    m_workspaceLayoutMode->addItem(
        QStringLiteral("Force vertical column"),
        OverviewConfig::ForceVerticalWorkspaces);

    auto *kdeGridNote = new QLabel(
        QStringLiteral("When \"Follow KDE Virtual Desktops grid\" is selected, KDE's System Settings → Virtual Desktops \"Rows\" setting controls both KWin's native desktop switching direction and the 1D/2D workspace grid in Overview."),
        desktopLayoutGroup);
    kdeGridNote->setWordWrap(true);

    m_openVirtualDesktopsBtn = new QPushButton(QStringLiteral("Open KDE Virtual Desktops Settings…"), desktopLayoutGroup);

    m_verticalHint = new QLabel(
        QStringLiteral("Tip: in vertical layout you may want to bind desktop switching to Up/Down gestures."),
        desktopLayoutGroup);
    m_verticalHint->setWordWrap(true);

    m_showPeeks = new QCheckBox(QStringLiteral("Show adjacent workspace previews"), desktopLayoutGroup);

    m_adjacentPeekSizePct = new QSpinBox(desktopLayoutGroup);
    m_adjacentPeekSizePct->setRange(3, 18);
    m_adjacentPeekSizePct->setSingleStep(1);
    m_adjacentPeekSizePct->setSuffix(QStringLiteral("%"));

    m_overviewWheelDesktop = new QCheckBox(QStringLiteral("Switch virtual desktops with mouse wheel in Overview"), desktopLayoutGroup);
    m_invertOverviewWheel = new QCheckBox(QStringLiteral("Invert Overview mouse wheel direction"), desktopLayoutGroup);

    desktopLayoutForm->addRow(QStringLiteral("Layout mode:"), m_workspaceLayoutMode);
    desktopLayoutForm->addRow(QString(), kdeGridNote);
    desktopLayoutForm->addRow(QString(), m_openVirtualDesktopsBtn);
    desktopLayoutForm->addRow(QString(), m_verticalHint);
    desktopLayoutForm->addRow(QString(), m_showPeeks);
    desktopLayoutForm->addRow(QStringLiteral("Adjacent preview size:"), m_adjacentPeekSizePct);
    desktopLayoutForm->addRow(QString(), m_overviewWheelDesktop);
    desktopLayoutForm->addRow(QString(), m_invertOverviewWheel);
    workspacesLayout->addWidget(desktopLayoutGroup);

    auto *stripGroup = new QGroupBox(QStringLiteral("Workspace Thumbnails Strip"), workspacesContent);
    auto *stripForm = new QFormLayout(stripGroup);

    m_showStrip = new QCheckBox(QStringLiteral("Show workspace thumbnails strip"), stripGroup);

    m_stripPosition = new QComboBox(stripGroup);
    m_stripPosition->addItem(QStringLiteral("Automatic (Top or Right)"), OverviewConfig::StripPosAuto);
    m_stripPosition->addItem(QStringLiteral("Top"), OverviewConfig::StripPosTop);
    m_stripPosition->addItem(QStringLiteral("Bottom"), OverviewConfig::StripPosBottom);
    m_stripPosition->addItem(QStringLiteral("Left"), OverviewConfig::StripPosLeft);
    m_stripPosition->addItem(QStringLiteral("Right"), OverviewConfig::StripPosRight);

    m_stripAlignment = new QComboBox(stripGroup);
    m_stripAlignment->addItem(QStringLiteral("Center"), OverviewConfig::AlignCenter);
    m_stripAlignment->addItem(QStringLiteral("Start (Left / Top)"), OverviewConfig::AlignStart);
    m_stripAlignment->addItem(QStringLiteral("End (Right / Bottom)"), OverviewConfig::AlignEnd);

    m_stripScalePct = new QSpinBox(stripGroup);
    m_stripScalePct->setRange(60, 150);
    m_stripScalePct->setSingleStep(5);
    m_stripScalePct->setSuffix(QStringLiteral("%"));

    m_showWorkspaceLabels = new QCheckBox(QStringLiteral("Show workspace name labels"), stripGroup);
    m_showStripInApps = new QCheckBox(QStringLiteral("Keep workspace strip visible in App Grid"), stripGroup);

    stripForm->addRow(QString(), m_showStrip);
    stripForm->addRow(QStringLiteral("Strip position:"), m_stripPosition);
    stripForm->addRow(QStringLiteral("Strip alignment:"), m_stripAlignment);
    stripForm->addRow(QStringLiteral("Thumbnail scale:"), m_stripScalePct);
    stripForm->addRow(QString(), m_showWorkspaceLabels);
    stripForm->addRow(QString(), m_showStripInApps);
    workspacesLayout->addWidget(stripGroup);
    workspacesLayout->addStretch(1);

    // Tab 3: Layout & Behavior
    QWidget *layoutContent = nullptr;
    auto *layoutTabLayout = makeScrollTab(QStringLiteral("Layout & Behavior"), &layoutContent);

    auto *searchGroup = new QGroupBox(QStringLiteral("Search Bar"), layoutContent);
    auto *searchForm = new QFormLayout(searchGroup);

    m_searchBarPosition = new QComboBox(searchGroup);
    m_searchBarPosition->addItem(QStringLiteral("Top"), OverviewConfig::SearchPosTop);
    m_searchBarPosition->addItem(QStringLiteral("Bottom (above dock)"), OverviewConfig::SearchPosBottom);
    m_searchBarPosition->addItem(QStringLiteral("Hidden until typing"), OverviewConfig::SearchPosHiddenUntilTyping);
    m_searchBarPosition->addItem(QStringLiteral("Disabled"), OverviewConfig::SearchPosDisabled);

    m_searchBarAlignment = createAlignmentCombo(searchGroup, false);

    m_searchBarWidthPct = new QSpinBox(searchGroup);
    m_searchBarWidthPct->setRange(25, 80);
    m_searchBarWidthPct->setSingleStep(1);
    m_searchBarWidthPct->setSuffix(QStringLiteral("%"));

    searchForm->addRow(QStringLiteral("Position:"), m_searchBarPosition);
    searchForm->addRow(QStringLiteral("Alignment:"), m_searchBarAlignment);
    searchForm->addRow(QStringLiteral("Width:"), m_searchBarWidthPct);
    layoutTabLayout->addWidget(searchGroup);

    auto *stageGroup = new QGroupBox(QStringLiteral("Window Thumbnails & Stage"), layoutContent);
    auto *stageForm = new QFormLayout(stageGroup);

    m_showWindowTitles = new QCheckBox(QStringLiteral("Show window titles"), stageGroup);
    m_showWindowCloseButtons = new QCheckBox(QStringLiteral("Show window close buttons"), stageGroup);
    m_showStageFrame = new QCheckBox(QStringLiteral("Show frosted stage frame behind windows"), stageGroup);

    m_windowHeapPadding = new QSpinBox(stageGroup);
    m_windowHeapPadding->setRange(4, 36);
    m_windowHeapPadding->setSingleStep(2);
    m_windowHeapPadding->setSuffix(QStringLiteral(" px"));

    m_backdropClickAction = new QComboBox(stageGroup);
    m_backdropClickAction->addItem(QStringLiteral("Exit to Desktop"), OverviewConfig::BackdropExitToDesktop);
    m_backdropClickAction->addItem(QStringLiteral("Step back (App Grid → Overview → Desktop)"), OverviewConfig::BackdropStepBack);
    m_backdropClickAction->addItem(QStringLiteral("Do nothing"), OverviewConfig::BackdropDisabled);

    stageForm->addRow(QString(), m_showWindowTitles);
    stageForm->addRow(QString(), m_showWindowCloseButtons);
    stageForm->addRow(QString(), m_showStageFrame);
    stageForm->addRow(QStringLiteral("Window spacing:"), m_windowHeapPadding);
    stageForm->addRow(QStringLiteral("Clicking empty background:"), m_backdropClickAction);
    layoutTabLayout->addWidget(stageGroup);

    auto *panelsGroup = new QGroupBox(QStringLiteral("System Panels & Launch Behavior"), layoutContent);
    auto *panelsForm = new QFormLayout(panelsGroup);

    m_panelsMode = new QComboBox(panelsGroup);
    m_panelsMode->addItem(QStringLiteral("Top bar and dock"), OverviewConfig::TopAndDock);
    m_panelsMode->addItem(QStringLiteral("Top bar only"), OverviewConfig::TopOnly);
    m_panelsMode->addItem(QStringLiteral("Dock only"), OverviewConfig::DockOnly);
    m_panelsMode->addItem(QStringLiteral("None"), OverviewConfig::NoPanels);

    m_closeOnDockClick = new QCheckBox(QStringLiteral("Exit Overview / App Grid when clicking the dock"), panelsGroup);
    m_closeOnAppGridClick = new QCheckBox(QStringLiteral("Exit Overview / App Grid when clicking an app in App Grid"), panelsGroup);
    m_closeOnMetaNumber = new QCheckBox(QStringLiteral("Exit Overview / App Grid when activating dock apps with Meta+Number"), panelsGroup);
    m_doubleTapMetaApps = new QCheckBox(QStringLiteral("Double-tap Meta opens the App Grid"), panelsGroup);

    panelsForm->addRow(QStringLiteral("Panels shown in Overview:"), m_panelsMode);
    panelsForm->addRow(QString(), m_closeOnDockClick);
    panelsForm->addRow(QString(), m_closeOnAppGridClick);
    panelsForm->addRow(QString(), m_closeOnMetaNumber);
    panelsForm->addRow(QString(), m_doubleTapMetaApps);
    layoutTabLayout->addWidget(panelsGroup);
    layoutTabLayout->addStretch(1);

    // Tab 4: App Grid & Folders
    QWidget *appsContent = nullptr;
    auto *appsLayout = makeScrollTab(QStringLiteral("App Grid & Folders"), &appsContent);

    auto *gridGroup = new QGroupBox(QStringLiteral("App Grid Position & Geometry"), appsContent);
    auto *gridForm = new QFormLayout(gridGroup);

    m_appGridOrientation = new QComboBox(gridGroup);
    m_appGridOrientation->addItem(QStringLiteral("Horizontal"), OverviewConfig::Horizontal);
    m_appGridOrientation->addItem(QStringLiteral("Vertical"), OverviewConfig::Vertical);

    m_appGridScrollAxis = new QComboBox(gridGroup);
    m_appGridScrollAxis->addItem(QStringLiteral("Automatic"), OverviewConfig::AutoScrollAxis);
    m_appGridScrollAxis->addItem(QStringLiteral("Left / Right swipe"), OverviewConfig::HorizontalScrollAxis);
    m_appGridScrollAxis->addItem(QStringLiteral("Up / Down swipe"), OverviewConfig::VerticalScrollAxis);

    m_appGridHAlignment = createAlignmentCombo(gridGroup, false);
    m_appGridVAlignment = createAlignmentCombo(gridGroup, true);

    m_appGridWidthPct = new QSpinBox(gridGroup);
    m_appGridWidthPct->setRange(50, 100);
    m_appGridWidthPct->setSingleStep(2);
    m_appGridWidthPct->setSuffix(QStringLiteral("%"));

    m_appGridHeightPct = new QSpinBox(gridGroup);
    m_appGridHeightPct->setRange(50, 100);
    m_appGridHeightPct->setSingleStep(2);
    m_appGridHeightPct->setSuffix(QStringLiteral("%"));

    m_gridCols = new QSpinBox(gridGroup);
    m_gridCols->setRange(4, 10);

    m_gridRows = new QSpinBox(gridGroup);
    m_gridRows->setRange(3, 8);

    m_appGridIconScalePct = new QSpinBox(gridGroup);
    m_appGridIconScalePct->setRange(65, 140);
    m_appGridIconScalePct->setSingleStep(5);
    m_appGridIconScalePct->setSuffix(QStringLiteral("%"));

    m_showAppLabels = new QCheckBox(QStringLiteral("Show application name labels"), gridGroup);

    m_pageDotsPosition = new QComboBox(gridGroup);
    m_pageDotsPosition->addItem(QStringLiteral("Automatic"), OverviewConfig::DotsPosAuto);
    m_pageDotsPosition->addItem(QStringLiteral("Bottom"), OverviewConfig::DotsPosBottom);
    m_pageDotsPosition->addItem(QStringLiteral("Top"), OverviewConfig::DotsPosTop);
    m_pageDotsPosition->addItem(QStringLiteral("Left"), OverviewConfig::DotsPosLeft);
    m_pageDotsPosition->addItem(QStringLiteral("Right"), OverviewConfig::DotsPosRight);
    m_pageDotsPosition->addItem(QStringLiteral("Hidden"), OverviewConfig::DotsPosHidden);

    m_hideDockedApps = new QCheckBox(QStringLiteral("Hide applications pinned to the Dock in App Grid"), gridGroup);
    m_appGridFreePlacement = new QCheckBox(QStringLiteral("Allow free icon placement (empty slots on pages)"), gridGroup);
    m_showSortPageContextMenu = new QCheckBox(QStringLiteral("Show \"Sort this page\" in right-click menu"), gridGroup);

    gridForm->addRow(QStringLiteral("Page orientation:"), m_appGridOrientation);
    gridForm->addRow(QStringLiteral("Scroll direction:"), m_appGridScrollAxis);
    gridForm->addRow(QStringLiteral("Horizontal alignment:"), m_appGridHAlignment);
    gridForm->addRow(QStringLiteral("Vertical alignment:"), m_appGridVAlignment);
    gridForm->addRow(QStringLiteral("Grid area width:"), m_appGridWidthPct);
    gridForm->addRow(QStringLiteral("Grid area height:"), m_appGridHeightPct);
    gridForm->addRow(QStringLiteral("Columns:"), m_gridCols);
    gridForm->addRow(QStringLiteral("Rows:"), m_gridRows);
    gridForm->addRow(QStringLiteral("Icon size scale:"), m_appGridIconScalePct);
    gridForm->addRow(QString(), m_showAppLabels);
    gridForm->addRow(QStringLiteral("Page indicator dots:"), m_pageDotsPosition);
    gridForm->addRow(QString(), m_hideDockedApps);
    gridForm->addRow(QString(), m_appGridFreePlacement);
    gridForm->addRow(QString(), m_showSortPageContextMenu);
    appsLayout->addWidget(gridGroup);

    auto *foldersGroup = new QGroupBox(QStringLiteral("Folders & Reset"), appsContent);
    auto *foldersForm = new QFormLayout(foldersGroup);

    m_folderMode = new QComboBox(foldersGroup);
    m_folderMode->addItem(QStringLiteral("Drag onto icon & right-click menu"), OverviewConfig::FoldersDragAndMenu);
    m_folderMode->addItem(QStringLiteral("Right-click menu only"), OverviewConfig::FoldersMenuOnly);
    m_folderMode->addItem(QStringLiteral("Disabled"), OverviewConfig::FoldersDisabled);

    m_folderPopupPosition = new QComboBox(foldersGroup);
    m_folderPopupPosition->addItem(QStringLiteral("Center of screen"), OverviewConfig::FolderPosCenter);
    m_folderPopupPosition->addItem(QStringLiteral("Near clicked folder"), OverviewConfig::FolderPosNearIcon);

    m_folderCols = new QSpinBox(foldersGroup);
    m_folderCols->setRange(2, 6);

    m_folderRows = new QSpinBox(foldersGroup);
    m_folderRows->setRange(2, 6);

    m_folderViewMode = new QComboBox(foldersGroup);
    m_folderViewMode->addItem(QStringLiteral("Paginated (pages)"), OverviewConfig::FolderPaginated);
    m_folderViewMode->addItem(QStringLiteral("Single page (scrollable)"), OverviewConfig::FolderScrollable);

    m_resetLayoutBtn = new QPushButton(QStringLiteral("Reset App Grid Layout to Alphabetical"), foldersGroup);

    foldersForm->addRow(QStringLiteral("Folder creation:"), m_folderMode);
    foldersForm->addRow(QStringLiteral("Folder popup position:"), m_folderPopupPosition);
    foldersForm->addRow(QStringLiteral("Folder columns:"), m_folderCols);
    foldersForm->addRow(QStringLiteral("Folder rows:"), m_folderRows);
    foldersForm->addRow(QStringLiteral("Folder view mode:"), m_folderViewMode);
    foldersForm->addRow(QString(), m_resetLayoutBtn);
    appsLayout->addWidget(foldersGroup);
    appsLayout->addStretch(1);

    const QComboBox *combos[] = {
        m_swipe3Up, m_swipe3Down, m_swipe3Left, m_swipe3Right,
        m_swipe4Up, m_swipe4Down, m_swipe4Left, m_swipe4Right,
        m_workspaceLayoutMode, m_stripPosition, m_stripAlignment,
        m_searchBarPosition, m_searchBarAlignment,
        m_backdropClickAction, m_panelsMode,
        m_appGridOrientation, m_appGridScrollAxis,
        m_appGridHAlignment, m_appGridVAlignment,
        m_pageDotsPosition, m_folderMode, m_folderPopupPosition, m_folderViewMode,
    };
    for (const QComboBox *combo : combos) {
        connect(combo, &QComboBox::currentIndexChanged, this, &OverviewSettingsWidget::emitChangedIfReady);
    }

    const QDoubleSpinBox *doubleSpins[] = {
        m_swipeGain, m_swipeVelocity,
    };
    for (const QDoubleSpinBox *spin : doubleSpins) {
        connect(spin, &QDoubleSpinBox::valueChanged, this, &OverviewSettingsWidget::emitChangedIfReady);
    }

    const QSpinBox *spins[] = {
        m_swipeDeadzonePct, m_swipeCommitPct, m_swipeCooldownMs,
        m_adjacentPeekSizePct, m_stripScalePct,
        m_searchBarWidthPct, m_windowHeapPadding,
        m_appGridWidthPct, m_appGridHeightPct, m_gridCols, m_gridRows, m_appGridIconScalePct,
        m_folderCols, m_folderRows,
    };
    for (const QSpinBox *spin : spins) {
        connect(spin, &QSpinBox::valueChanged, this, &OverviewSettingsWidget::emitChangedIfReady);
    }

    const QCheckBox *checks[] = {
        m_showPeeks, m_overviewWheelDesktop, m_invertOverviewWheel,
        m_showStrip, m_showWorkspaceLabels, m_showStripInApps,
        m_showWindowTitles, m_showWindowCloseButtons, m_showStageFrame,
        m_closeOnDockClick, m_closeOnAppGridClick, m_closeOnMetaNumber, m_doubleTapMetaApps,
        m_showAppLabels, m_hideDockedApps, m_appGridFreePlacement, m_showSortPageContextMenu,
    };
    for (const QCheckBox *check : checks) {
        connect(check, &QCheckBox::toggled, this, &OverviewSettingsWidget::emitChangedIfReady);
    }

    connect(m_workspaceLayoutMode, &QComboBox::currentIndexChanged, this, &OverviewSettingsWidget::updateLayoutModeHints);
    connect(m_showStrip, &QCheckBox::toggled, this, &OverviewSettingsWidget::updateStripControlsEnabled);
    connect(m_showPeeks, &QCheckBox::toggled, this, &OverviewSettingsWidget::updatePeekControlsEnabled);
    connect(m_overviewWheelDesktop, &QCheckBox::toggled, this, &OverviewSettingsWidget::updateWheelControlsEnabled);
    connect(m_searchBarPosition, &QComboBox::currentIndexChanged, this, &OverviewSettingsWidget::updateSearchControlsEnabled);
    connect(m_panelsMode, &QComboBox::currentIndexChanged, this, &OverviewSettingsWidget::updateCloseOnDockClickEnabled);
    connect(m_folderMode, &QComboBox::currentIndexChanged, this, &OverviewSettingsWidget::updateFolderControlsEnabled);

    connect(m_applyQuickSetupBtn, &QPushButton::clicked, this, &OverviewSettingsWidget::applyQuickSetup);
    connect(m_restoreStockBtn, &QPushButton::clicked, this, &OverviewSettingsWidget::restoreStockDefaults);

    connect(m_openVirtualDesktopsBtn, &QPushButton::clicked, this, []() {
        QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_kwin_virtualdesktops")});
    });

    connect(m_resetLayoutBtn, &QPushButton::clicked, this, []() {
        QFile::remove(QDir::homePath() + QLatin1String(PlasmaPlusBrand::kLayoutRelPath));
        callKWinEffectsMethod(QStringLiteral("reconfigureEffect"), QString::fromLatin1(PlasmaPlusBrand::kEffectId));
        emitPlasmaPlusReloadSignal();
    });

    setConfig(OverviewConfig::OverviewConfig{});
    refreshIntegrationStatus();
}

void OverviewSettingsWidget::refreshIntegrationStatus()
{
    auto kwinCfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
    kwinCfg->reparseConfiguration();
    const KConfigGroup plugins = kwinCfg->group(QStringLiteral("Plugins"));

    const bool effectEnabled = plugins.readEntry(QString::fromLatin1(PlasmaPlusBrand::kEffectEnabledKey), false);
    const bool overviewOff = !plugins.readEntry(QStringLiteral("overviewEnabled"), true);
    const bool windowviewOff = !plugins.readEntry(QStringLiteral("windowviewEnabled"), true);
    const bool zoomOff = !plugins.readEntry(QStringLiteral("zoomEnabled"), true);
    const bool conflictsDisabled = overviewOff && windowviewOff && zoomOff;

    bool dbusOk = false;
    const QList<QKeySequence> liveKeys = queryKGlobalAccelShortcutKeys(
        {QStringLiteral("kwin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutToggle),
         QStringLiteral("KWin"),
         QString()},
        &dbusOk);
    bool metaBound = false;
    if (dbusOk) {
        const QKeySequence metaKey(Qt::Key_Meta);
        for (const QKeySequence &ks : liveKeys) {
            if (ks == metaKey) {
                metaBound = true;
                break;
            }
        }
    } else {
        const QString metaCmd = kwinCfg->group(QStringLiteral("ModifierOnlyShortcuts")).readEntry(QStringLiteral("Meta"), QString());
        metaBound = metaCmd.contains(QLatin1String(PlasmaPlusBrand::kShortcutToggle));
        auto shortcutsCfg = KSharedConfig::openConfig(QStringLiteral("kglobalshortcutsrc"));
        shortcutsCfg->reparseConfiguration();
        const KConfigGroup kwinShortcuts = shortcutsCfg->group(QStringLiteral("kwin"));
        const QString rawToggle = kwinShortcuts.readEntry(QString::fromLatin1(PlasmaPlusBrand::kShortcutToggle), QString());
        const QString activeShortcuts = rawToggle.section(QLatin1Char(','), 0, 0);
        const QStringList activeKeys = activeShortcuts.split(QLatin1Char('\t'), Qt::SkipEmptyParts);
        if (activeKeys.contains(QStringLiteral("Meta"))) {
            metaBound = true;
        }
    }

    const QString backupDir = backupDirPath();
    const bool hasBackup = QFileInfo::exists(backupDir + QStringLiteral("/state.ini"))
        || QFileInfo::exists(backupDir + QStringLiteral("/kwinrc.orig"))
        || QFileInfo::exists(backupDir + QStringLiteral("/kglobalshortcutsrc.orig"));

    m_restoreStockBtn->setEnabled(hasBackup);

    QString status = QStringLiteral("Effect enabled: %1  |  Conflicting effects disabled: %2  |  Standalone Meta bound: %3")
                         .arg(effectEnabled ? QStringLiteral("Yes") : QStringLiteral("No"),
                              conflictsDisabled ? QStringLiteral("Yes") : QStringLiteral("No"),
                              metaBound ? QStringLiteral("Yes") : QStringLiteral("No"));
    if (hasBackup) {
        status += QStringLiteral("  |  Backup: Ready");
    }
    m_integrationStatusLabel->setText(status);
}

void OverviewSettingsWidget::applyQuickSetup()
{
    const QString cfgDir = userConfigDir();
    const QString kwinrcPath = cfgDir + QStringLiteral("/kwinrc");
    const QString shortcutsPath = cfgDir + QStringLiteral("/kglobalshortcutsrc");

    const QString backupDir = backupDirPath();
    std::error_code ec;
    std::filesystem::create_directories(
        std::filesystem::path(backupDir.toUtf8().constData()), ec);
    const QString kwinBackupPath = backupDir + QStringLiteral("/kwinrc.orig");
    const QString shortcutsBackupPath = backupDir + QStringLiteral("/kglobalshortcutsrc.orig");
    const QString statePath = backupDir + QStringLiteral("/state.ini");

    // Preserve the user's original config files and live shortcut bindings on the very first run only
    if (!QFileInfo::exists(statePath) && !QFileInfo::exists(kwinBackupPath) && !QFileInfo::exists(shortcutsBackupPath)) {
        const bool kwinrcExisted = QFileInfo::exists(kwinrcPath);
        const bool shortcutsExisted = QFileInfo::exists(shortcutsPath);
        if (kwinrcExisted) {
            QFile::copy(kwinrcPath, kwinBackupPath);
        }
        if (shortcutsExisted) {
            QFile::copy(shortcutsPath, shortcutsBackupPath);
        }
        QSettings state(statePath, QSettings::IniFormat);
        state.setValue(QStringLiteral("kwinrcExisted"), kwinrcExisted);
        state.setValue(QStringLiteral("shortcutsExisted"), shortcutsExisted);

        auto snapshotShortcut = [&](const QString &stateKey, const QStringList &actionId) {
            bool ok = false;
            QList<QKeySequence> keys = queryKGlobalAccelShortcutKeys(actionId, &ok);
            if (!ok) {
                keys = readShortcutsFromConfigFile(shortcutsPath, actionId.at(0), actionId.at(1));
            }
            state.setValue(stateKey, keySequencesToStrings(keys));
            state.setValue(stateKey + QStringLiteral("Saved"), true);
        };
        snapshotShortcut(QStringLiteral("origLauncherKeys"),
                         {QStringLiteral("plasmashell"),
                          QStringLiteral("activate application launcher"),
                          QStringLiteral("plasmashell"),
                          QString()});
        snapshotShortcut(QStringLiteral("origOverviewKeys"),
                         {QStringLiteral("kwin"),
                          QStringLiteral("Overview"),
                          QStringLiteral("KWin"),
                          QString()});
        snapshotShortcut(QStringLiteral("origNextActivityKeys"),
                         {QStringLiteral("plasmashell"),
                          QStringLiteral("next activity"),
                          QStringLiteral("plasmashell"),
                          QString()});
        state.sync();
    }

    auto kwinCfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
    kwinCfg->reparseConfiguration();
    KConfigGroup plugins = kwinCfg->group(QStringLiteral("Plugins"));
    plugins.writeEntry(QString::fromLatin1(PlasmaPlusBrand::kEffectEnabledKey), true);
    plugins.writeEntry(QStringLiteral("overviewEnabled"), false);
    plugins.writeEntry(QStringLiteral("windowviewEnabled"), false);
    plugins.writeEntry(QStringLiteral("zoomEnabled"), false);

    KConfigGroup modifierShortcuts = kwinCfg->group(QStringLiteral("ModifierOnlyShortcuts"));
    modifierShortcuts.writeEntry(QStringLiteral("Meta"), QString::fromLatin1(PlasmaPlusBrand::kModifierOnlyMetaCommand));
    kwinCfg->sync();

    callKWinEffectsMethod(QStringLiteral("unloadEffect"), QStringLiteral("overview"), true);
    callKWinEffectsMethod(QStringLiteral("unloadEffect"), QStringLiteral("windowview"), true);
    callKWinEffectsMethod(QStringLiteral("unloadEffect"), QStringLiteral("zoom"), true);
    callKWinReconfigure(true);
    callKWinEffectsMethod(QStringLiteral("loadEffect"), QString::fromLatin1(PlasmaPlusBrand::kEffectId), true);
    callKWinEffectsMethod(QStringLiteral("reconfigureEffect"), QString::fromLatin1(PlasmaPlusBrand::kEffectId), true);

    // Reassign Meta, Meta+W, and Meta+A via org.kde.kglobalaccel from systemsettings
    // (never inside plasmaplus.so/kwin_wayland) so stock actions keep secondary keys like Alt+F1.
    const QKeySequence metaKey(Qt::Key_Meta);
    const QKeySequence metaWKey(Qt::META | Qt::Key_W);
    const QKeySequence metaAKey(Qt::META | Qt::Key_A);
    KGlobalAccel::stealShortcutSystemwide(metaKey);
    KGlobalAccel::stealShortcutSystemwide(metaWKey);
    KGlobalAccel::stealShortcutSystemwide(metaAKey);

    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("kwin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutToggle),
         QStringLiteral("KWin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutToggleText)},
        {metaKey, metaWKey});
    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("kwin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutApps),
         QStringLiteral("KWin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutAppsText)},
        {metaAKey});

    emitPlasmaPlusReloadSignal();
    refreshIntegrationStatus();
}

void OverviewSettingsWidget::restoreStockDefaults()
{
    auto kwinCfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));

    const QString backupDir = backupDirPath();
    const QString kwinBackupPath = backupDir + QStringLiteral("/kwinrc.orig");
    const QString shortcutsBackupPath = backupDir + QStringLiteral("/kglobalshortcutsrc.orig");
    const QString statePath = backupDir + QStringLiteral("/state.ini");

    const bool hasState = QFileInfo::exists(statePath);
    QSettings state(statePath, QSettings::IniFormat);

    // Put back only the keys applyQuickSetup() changed. The snapshot can be months old, so copying
    // the whole file back would discard every unrelated setting changed since.
    kwinCfg->reparseConfiguration();
    const KSharedConfig::Ptr originalCfg = KSharedConfig::openConfig(kwinBackupPath, KConfig::SimpleConfig);
    const auto restoreKey = [&](const QString &groupName, const QString &key) {
        KConfigGroup live = kwinCfg->group(groupName);
        const KConfigGroup original = originalCfg->group(groupName);
        if (original.hasKey(key)) {
            live.writeEntry(key, original.readEntry(key, QString()));
        } else {
            live.deleteEntry(key);
        }
    };
    const QString pluginsGroup = QStringLiteral("Plugins");
    restoreKey(pluginsGroup, QStringLiteral("overviewEnabled"));
    restoreKey(pluginsGroup, QStringLiteral("windowviewEnabled"));
    restoreKey(pluginsGroup, QStringLiteral("zoomEnabled"));
    restoreKey(QStringLiteral("ModifierOnlyShortcuts"), QStringLiteral("Meta"));

    // install.sh enables the effect before the first snapshot, so the snapshot cannot tell us to
    // turn it off again.
    kwinCfg->group(pluginsGroup).writeEntry(QString::fromLatin1(PlasmaPlusBrand::kEffectEnabledKey), false);
    KConfigGroup modifierShortcuts = kwinCfg->group(QStringLiteral("ModifierOnlyShortcuts"));
    if (modifierShortcuts.readEntry(QStringLiteral("Meta"), QString())
            .contains(QLatin1String(PlasmaPlusBrand::kShortcutToggle))) {
        modifierShortcuts.deleteEntry(QStringLiteral("Meta"));
    }
    kwinCfg->sync();

    callKWinEffectsMethod(QStringLiteral("unloadEffect"), QString::fromLatin1(PlasmaPlusBrand::kEffectId), true);
    callKWinReconfigure(true);

    const KConfigGroup restoredPlugins = kwinCfg->group(QStringLiteral("Plugins"));
    if (restoredPlugins.readEntry(QStringLiteral("overviewEnabled"), true)) {
        callKWinEffectsMethod(QStringLiteral("loadEffect"), QStringLiteral("overview"), true);
    }
    if (restoredPlugins.readEntry(QStringLiteral("windowviewEnabled"), true)) {
        callKWinEffectsMethod(QStringLiteral("loadEffect"), QStringLiteral("windowview"), true);
    }
    if (restoredPlugins.readEntry(QStringLiteral("zoomEnabled"), true)) {
        callKWinEffectsMethod(QStringLiteral("loadEffect"), QStringLiteral("zoom"), true);
    }

    // Clear Plasma Plus shortcuts first, then restore stock/original KDE bindings live via D-Bus
    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("kwin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutToggle),
         QStringLiteral("KWin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutToggleText)},
        {});
    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("kwin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutApps),
         QStringLiteral("KWin"),
         QString::fromLatin1(PlasmaPlusBrand::kShortcutAppsText)},
        {});

    auto resolveRestoredKeys = [&](const QString &stateKey,
                                   const QString &groupName,
                                   const QString &actionKey,
                                   const QList<QKeySequence> &fallback) -> QList<QKeySequence> {
        if (hasState && state.value(stateKey + QStringLiteral("Saved"), false).toBool()) {
            return keySequencesFromStrings(state.value(stateKey).toStringList());
        }
        if (QFileInfo::exists(shortcutsBackupPath)) {
            const QList<QKeySequence> fromBackup = readShortcutsFromConfigFile(shortcutsBackupPath, groupName, actionKey);
            if (!fromBackup.isEmpty()) {
                return fromBackup;
            }
        }
        return fallback;
    };

    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("plasmashell"),
         QStringLiteral("activate application launcher"),
         QStringLiteral("plasmashell"),
         QString()},
        resolveRestoredKeys(QStringLiteral("origLauncherKeys"),
                            QStringLiteral("plasmashell"),
                            QStringLiteral("activate application launcher"),
                            {QKeySequence(Qt::Key_Meta), QKeySequence(Qt::ALT | Qt::Key_F1)}));
    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("kwin"),
         QStringLiteral("Overview"),
         QStringLiteral("KWin"),
         QString()},
        resolveRestoredKeys(QStringLiteral("origOverviewKeys"),
                            QStringLiteral("kwin"),
                            QStringLiteral("Overview"),
                            {QKeySequence(Qt::META | Qt::Key_W)}));
    setKGlobalAccelForeignShortcutKeys(
        {QStringLiteral("plasmashell"),
         QStringLiteral("next activity"),
         QStringLiteral("plasmashell"),
         QString()},
        resolveRestoredKeys(QStringLiteral("origNextActivityKeys"),
                            QStringLiteral("plasmashell"),
                            QStringLiteral("next activity"),
                            {QKeySequence(Qt::META | Qt::Key_A)}));

    // Retire the used snapshot so the next setup records the settings of that moment
    for (const QString &path : {kwinBackupPath, shortcutsBackupPath, statePath}) {
        if (QFileInfo::exists(path)) {
            const QString retired = path + QStringLiteral(".restored");
            QFile::remove(retired);
            QFile::rename(path, retired);
        }
    }

    emitPlasmaPlusReloadSignal();
    refreshIntegrationStatus();
    Q_EMIT integrationRestored();
}

QComboBox *OverviewSettingsWidget::createActionCombo(QWidget *parent)
{
    auto *combo = new QComboBox(parent);
    combo->addItem(QStringLiteral("Disabled"), OverviewConfig::Disabled);
    combo->addItem(QStringLiteral("Stage up (Desktop -> Overview -> App Grid)"), OverviewConfig::StageAdvance);
    combo->addItem(QStringLiteral("Stage down (App Grid -> Overview -> Desktop)"), OverviewConfig::StageRetreat);
    combo->addItem(QStringLiteral("Open Overview"), OverviewConfig::OverviewOpen);
    combo->addItem(QStringLiteral("Close Overview"), OverviewConfig::OverviewClose);
    combo->addItem(QStringLiteral("Toggle Overview"), OverviewConfig::OverviewToggle);
    combo->addItem(QStringLiteral("Open App Grid"), OverviewConfig::AppsOpen);
    combo->addItem(QStringLiteral("Close App Grid"), OverviewConfig::AppsClose);
    combo->addItem(QStringLiteral("Toggle App Grid"), OverviewConfig::AppsToggle);
    combo->addItem(QStringLiteral("Next virtual desktop"), OverviewConfig::NextDesktop);
    combo->addItem(QStringLiteral("Previous virtual desktop"), OverviewConfig::PrevDesktop);
    return combo;
}

QComboBox *OverviewSettingsWidget::createAlignmentCombo(QWidget *parent, bool vertical)
{
    auto *combo = new QComboBox(parent);
    combo->addItem(QStringLiteral("Center"), OverviewConfig::AlignCenter);
    combo->addItem(vertical ? QStringLiteral("Top") : QStringLiteral("Left"), OverviewConfig::AlignStart);
    combo->addItem(vertical ? QStringLiteral("Bottom") : QStringLiteral("Right"), OverviewConfig::AlignEnd);
    return combo;
}

void OverviewSettingsWidget::setComboByData(QComboBox *combo, int value)
{
    const int idx = combo->findData(value);
    combo->setCurrentIndex(idx >= 0 ? idx : 0);
}

void OverviewSettingsWidget::emitChangedIfReady()
{
    if (!m_updating) {
        Q_EMIT changed();
    }
}

void OverviewSettingsWidget::updateLayoutModeHints()
{
    m_verticalHint->setVisible(m_workspaceLayoutMode->currentData().toInt() == OverviewConfig::ForceVerticalWorkspaces);
}

void OverviewSettingsWidget::updateStripControlsEnabled()
{
    const bool enabled = m_showStrip->isChecked();
    m_stripPosition->setEnabled(enabled);
    m_stripAlignment->setEnabled(enabled);
    m_stripScalePct->setEnabled(enabled);
    m_showWorkspaceLabels->setEnabled(enabled);
    m_showStripInApps->setEnabled(enabled);
}

void OverviewSettingsWidget::updatePeekControlsEnabled()
{
    m_adjacentPeekSizePct->setEnabled(m_showPeeks->isChecked());
}

void OverviewSettingsWidget::updateWheelControlsEnabled()
{
    m_invertOverviewWheel->setEnabled(m_overviewWheelDesktop->isChecked());
}

void OverviewSettingsWidget::updateSearchControlsEnabled()
{
    const bool enabled = m_searchBarPosition->currentData().toInt() != OverviewConfig::SearchPosDisabled;
    m_searchBarAlignment->setEnabled(enabled);
    m_searchBarWidthPct->setEnabled(enabled);
}

void OverviewSettingsWidget::updateCloseOnDockClickEnabled()
{
    m_closeOnDockClick->setEnabled(m_panelsMode->currentData().toInt() != OverviewConfig::NoPanels);
}

void OverviewSettingsWidget::updateFolderControlsEnabled()
{
    const bool enabled = m_folderMode->currentData().toInt() != OverviewConfig::FoldersDisabled;
    m_folderPopupPosition->setEnabled(enabled);
    m_folderCols->setEnabled(enabled);
    m_folderRows->setEnabled(enabled);
    m_folderViewMode->setEnabled(enabled);
}

void OverviewSettingsWidget::setConfig(const OverviewConfig::OverviewConfig &rawCfg)
{
    const OverviewConfig::OverviewConfig cfg = OverviewConfig::clampOverviewConfig(rawCfg);
    m_updating = true;

    setComboByData(m_swipe3Up, cfg.swipe3Up);
    setComboByData(m_swipe3Down, cfg.swipe3Down);
    setComboByData(m_swipe3Left, cfg.swipe3Left);
    setComboByData(m_swipe3Right, cfg.swipe3Right);
    setComboByData(m_swipe4Up, cfg.swipe4Up);
    setComboByData(m_swipe4Down, cfg.swipe4Down);
    setComboByData(m_swipe4Left, cfg.swipe4Left);
    setComboByData(m_swipe4Right, cfg.swipe4Right);

    m_swipeGain->setValue(cfg.swipeGain);
    m_swipeDeadzonePct->setValue(qRound(cfg.swipeDeadzone * 100.0));
    m_swipeCommitPct->setValue(qRound(cfg.swipeCommitThreshold * 100.0));
    m_swipeVelocity->setValue(cfg.swipeVelocityThreshold);
    m_swipeCooldownMs->setValue(cfg.swipeCooldownMs);

    setComboByData(m_workspaceLayoutMode, cfg.workspaceLayoutMode);
    m_showPeeks->setChecked(cfg.showAdjacentPeeks);
    m_adjacentPeekSizePct->setValue(cfg.adjacentPeekSizePct);
    m_overviewWheelDesktop->setChecked(cfg.overviewWheelSwitchDesktop);
    m_invertOverviewWheel->setChecked(cfg.invertOverviewWheel);

    m_showStrip->setChecked(cfg.showWorkspaceStrip);
    setComboByData(m_stripPosition, cfg.workspaceStripPosition);
    setComboByData(m_stripAlignment, cfg.workspaceStripAlignment);
    m_stripScalePct->setValue(cfg.workspaceStripScalePct);
    m_showWorkspaceLabels->setChecked(cfg.showWorkspaceLabels);
    m_showStripInApps->setChecked(cfg.showWorkspaceStripInApps);

    setComboByData(m_searchBarPosition, cfg.searchBarPosition);
    setComboByData(m_searchBarAlignment, cfg.searchBarAlignment);
    m_searchBarWidthPct->setValue(cfg.searchBarWidthPct);

    m_showWindowTitles->setChecked(cfg.showWindowTitles);
    m_showWindowCloseButtons->setChecked(cfg.showWindowCloseButtons);
    m_showStageFrame->setChecked(cfg.showStageFrame);
    m_windowHeapPadding->setValue(cfg.windowHeapPadding);
    setComboByData(m_backdropClickAction, cfg.backdropClickAction);

    setComboByData(m_panelsMode, cfg.systemPanelsMode);
    m_closeOnDockClick->setChecked(cfg.closeOnDockClick);
    m_closeOnAppGridClick->setChecked(cfg.closeOnAppGridClick);
    m_closeOnMetaNumber->setChecked(cfg.closeOnMetaNumber);
    m_doubleTapMetaApps->setChecked(cfg.doubleTapMetaApps);

    setComboByData(m_appGridOrientation, cfg.appGridOrientation);
    setComboByData(m_appGridScrollAxis, cfg.appGridScrollAxis);
    setComboByData(m_appGridHAlignment, cfg.appGridHAlignment);
    setComboByData(m_appGridVAlignment, cfg.appGridVAlignment);
    m_appGridWidthPct->setValue(cfg.appGridWidthPct);
    m_appGridHeightPct->setValue(cfg.appGridHeightPct);
    m_gridCols->setValue(cfg.appGridColumns);
    m_gridRows->setValue(cfg.appGridRows);
    m_appGridIconScalePct->setValue(cfg.appGridIconScalePct);
    m_showAppLabels->setChecked(cfg.showAppLabels);
    setComboByData(m_pageDotsPosition, cfg.pageDotsPosition);
    m_hideDockedApps->setChecked(cfg.hideDockedAppsInGrid);
    m_appGridFreePlacement->setChecked(cfg.appGridFreePlacement);
    m_showSortPageContextMenu->setChecked(cfg.showSortPageContextMenu);

    setComboByData(m_folderMode, cfg.folderMode);
    setComboByData(m_folderPopupPosition, cfg.folderPopupPosition);
    m_folderCols->setValue(cfg.folderColumns);
    m_folderRows->setValue(cfg.folderRows);
    setComboByData(m_folderViewMode, cfg.folderViewMode);

    updateLayoutModeHints();
    updateStripControlsEnabled();
    updatePeekControlsEnabled();
    updateWheelControlsEnabled();
    updateSearchControlsEnabled();
    updateCloseOnDockClickEnabled();
    updateFolderControlsEnabled();
    m_updating = false;
}

OverviewConfig::OverviewConfig OverviewSettingsWidget::config() const
{
    OverviewConfig::OverviewConfig cfg;
    cfg.swipe3Up = m_swipe3Up->currentData().toInt();
    cfg.swipe3Down = m_swipe3Down->currentData().toInt();
    cfg.swipe3Left = m_swipe3Left->currentData().toInt();
    cfg.swipe3Right = m_swipe3Right->currentData().toInt();
    cfg.swipe4Up = m_swipe4Up->currentData().toInt();
    cfg.swipe4Down = m_swipe4Down->currentData().toInt();
    cfg.swipe4Left = m_swipe4Left->currentData().toInt();
    cfg.swipe4Right = m_swipe4Right->currentData().toInt();

    cfg.swipeGain = m_swipeGain->value();
    cfg.swipeDeadzone = static_cast<double>(m_swipeDeadzonePct->value()) / 100.0;
    cfg.swipeCommitThreshold = static_cast<double>(m_swipeCommitPct->value()) / 100.0;
    cfg.swipeVelocityThreshold = m_swipeVelocity->value();
    cfg.swipeCooldownMs = m_swipeCooldownMs->value();

    cfg.workspaceLayoutMode = m_workspaceLayoutMode->currentData().toInt();
    cfg.workspaceOrientation = (cfg.workspaceLayoutMode == OverviewConfig::ForceVerticalWorkspaces)
        ? OverviewConfig::Vertical
        : OverviewConfig::Horizontal;
    cfg.showAdjacentPeeks = m_showPeeks->isChecked();
    cfg.adjacentPeekSizePct = m_adjacentPeekSizePct->value();
    cfg.overviewWheelSwitchDesktop = m_overviewWheelDesktop->isChecked();
    cfg.invertOverviewWheel = m_invertOverviewWheel->isChecked();

    cfg.showWorkspaceStrip = m_showStrip->isChecked();
    cfg.workspaceStripPosition = m_stripPosition->currentData().toInt();
    cfg.workspaceStripAlignment = m_stripAlignment->currentData().toInt();
    cfg.workspaceStripScalePct = m_stripScalePct->value();
    cfg.showWorkspaceLabels = m_showWorkspaceLabels->isChecked();
    cfg.showWorkspaceStripInApps = m_showStripInApps->isChecked();

    cfg.searchBarPosition = m_searchBarPosition->currentData().toInt();
    cfg.searchBarAlignment = m_searchBarAlignment->currentData().toInt();
    cfg.searchBarWidthPct = m_searchBarWidthPct->value();

    cfg.showWindowTitles = m_showWindowTitles->isChecked();
    cfg.showWindowCloseButtons = m_showWindowCloseButtons->isChecked();
    cfg.showStageFrame = m_showStageFrame->isChecked();
    cfg.windowHeapPadding = m_windowHeapPadding->value();
    cfg.backdropClickAction = m_backdropClickAction->currentData().toInt();

    cfg.systemPanelsMode = m_panelsMode->currentData().toInt();
    cfg.closeOnDockClick = m_closeOnDockClick->isChecked();
    cfg.closeOnAppGridClick = m_closeOnAppGridClick->isChecked();
    cfg.closeOnMetaNumber = m_closeOnMetaNumber->isChecked();
    cfg.doubleTapMetaApps = m_doubleTapMetaApps->isChecked();

    cfg.appGridOrientation = m_appGridOrientation->currentData().toInt();
    cfg.appGridScrollAxis = m_appGridScrollAxis->currentData().toInt();
    cfg.appGridHAlignment = m_appGridHAlignment->currentData().toInt();
    cfg.appGridVAlignment = m_appGridVAlignment->currentData().toInt();
    cfg.appGridWidthPct = m_appGridWidthPct->value();
    cfg.appGridHeightPct = m_appGridHeightPct->value();
    cfg.appGridColumns = m_gridCols->value();
    cfg.appGridRows = m_gridRows->value();
    cfg.appGridIconScalePct = m_appGridIconScalePct->value();
    cfg.showAppLabels = m_showAppLabels->isChecked();
    cfg.pageDotsPosition = m_pageDotsPosition->currentData().toInt();
    cfg.hideDockedAppsInGrid = m_hideDockedApps->isChecked();
    cfg.appGridFreePlacement = m_appGridFreePlacement->isChecked();
    cfg.showSortPageContextMenu = m_showSortPageContextMenu->isChecked();

    cfg.folderMode = m_folderMode->currentData().toInt();
    cfg.folderPopupPosition = m_folderPopupPosition->currentData().toInt();
    cfg.folderColumns = m_folderCols->value();
    cfg.folderRows = m_folderRows->value();
    cfg.folderViewMode = m_folderViewMode->currentData().toInt();

    return OverviewConfig::clampOverviewConfig(cfg);
}
