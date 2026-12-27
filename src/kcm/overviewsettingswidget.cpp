#include "overviewsettingswidget.h"
#include "brand.h"

#include <KConfig>
#include <KConfigGroup>
#include <KGlobalAccel>
#include <KSharedConfig>
#include <QCheckBox>
#include <QColorDialog>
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
#include <QEvent>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QFormLayout>
#include <QHBoxLayout>
#include <QKeySequence>
#include <QLabel>
#include <QLineEdit>
#include <QListWidget>
#include <QMessageBox>
#include <QProcess>
#include <QPushButton>
#include <QScrollArea>
#include <QSettings>
#include <QSignalBlocker>
#include <QSlider>
#include <QSpinBox>
#include <QStackedWidget>
#include <QStandardPaths>
#include <QStyle>
#include <QToolButton>
#include <QVBoxLayout>
#include <array>
#include <filesystem>
#include <system_error>

using Cfg = OverviewConfig::OverviewConfig;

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


// ---------------------------------------------------------------------------------------------
// Row builders. A row reads and writes one option of the schema in overviewconfig.h; range, reset
// button, search and visibility follow from that.
// ---------------------------------------------------------------------------------------------

OverviewSettingsWidget::Row &OverviewSettingsWidget::addRow(const char *key, const QString &label, QWidget *field)
{
    auto *line = new QWidget(m_form->parentWidget());
    auto *lineLayout = new QHBoxLayout(line);
    lineLayout->setContentsMargins(0, 0, 0, 0);
    lineLayout->addWidget(field);

    auto *reset = new QToolButton(line);
    reset->setAutoRaise(true);
    reset->setIcon(QIcon::fromTheme(QStringLiteral("edit-undo"), style()->standardIcon(QStyle::SP_ArrowBack)));
    reset->setToolTip(QStringLiteral("Reset to default"));
    reset->setAccessibleName(QStringLiteral("Reset %1 to default").arg(label));
    QSizePolicy policy = reset->sizePolicy();
    policy.setRetainSizeWhenHidden(true);
    reset->setSizePolicy(policy);
    lineLayout->addWidget(reset);
    lineLayout->addStretch(1);

    const bool isCheck = qobject_cast<QCheckBox *>(field) != nullptr;
    m_form->addRow(isCheck ? QString() : label + QLatin1Char(':'), line);
    field->setAccessibleName(label);

    Row row;
    row.page = m_pages.size() - 1;
    row.section = m_sections.size() - 1;
    row.form = m_form;
    row.line = line;
    row.field = field;
    row.reset = reset;
    row.key = QString::fromLatin1(key);
    row.searchText = (label + QLatin1Char(' ') + m_sections.last().title + QLatin1Char(' ') + m_pages.last().title).toLower();
    m_rows.append(row);

    const int index = m_rows.size() - 1;
    connect(reset, &QToolButton::clicked, this, [this, index]() {
        m_rows.at(index).load(Cfg{});
        onEdited();
    });
    return m_rows.last();
}

OverviewSettingsWidget::Row &OverviewSettingsWidget::addCheck(bool Cfg::*member, const QString &label)
{
    const char *key = nullptr;
    for (const auto &f : OverviewConfig::kBoolFields) {
        if (f.member == member) {
            key = f.key;
        }
    }
    auto *box = new QCheckBox(label, m_form->parentWidget());
    connect(box, &QCheckBox::toggled, this, &OverviewSettingsWidget::onEdited);
    Row &row = addRow(key, label, box);
    row.load = [box, member](const Cfg &cfg) { box->setChecked(cfg.*member); };
    row.store = [box, member](Cfg &cfg) { cfg.*member = box->isChecked(); };
    row.isDefault = [member](const Cfg &cfg) { return cfg.*member == Cfg{}.*member; };
    return row;
}

OverviewSettingsWidget::Row &OverviewSettingsWidget::addChoice(int Cfg::*member, const QString &label, const QList<Choice> &choices)
{
    const char *key = optionKey(member);
    auto *combo = new QComboBox(m_form->parentWidget());
    for (const Choice &choice : choices) {
        combo->addItem(choice.text, choice.value);
    }
    combo->setSizeAdjustPolicy(QComboBox::AdjustToContents);
    combo->setMinimumWidth(220);
    keepWheelForScrolling(combo);
    connect(combo, &QComboBox::currentIndexChanged, this, &OverviewSettingsWidget::onEdited);
    Row &row = addRow(key, label, combo);
    for (const Choice &choice : choices) {
        row.searchText += QLatin1Char(' ') + choice.text.toLower();
    }
    row.load = [combo, member](const Cfg &cfg) { combo->setCurrentIndex(qMax(0, combo->findData(cfg.*member))); };
    row.store = [combo, member](Cfg &cfg) { cfg.*member = combo->currentData().toInt(); };
    row.isDefault = [member](const Cfg &cfg) { return cfg.*member == Cfg{}.*member; };
    return row;
}

OverviewSettingsWidget::Row &OverviewSettingsWidget::addNumber(int Cfg::*member, const QString &label, const QString &suffix, int step, const QString &zeroText)
{
    const OverviewConfig::IntField *field = intField(member);
    auto *box = new QWidget(m_form->parentWidget());
    auto *layout = new QHBoxLayout(box);
    layout->setContentsMargins(0, 0, 0, 0);

    auto *spin = new QSpinBox(box);
    spin->setRange(field->min, field->max);
    spin->setSingleStep(step);
    spin->setSuffix(suffix);
    spin->setSpecialValueText(zeroText);
    spin->setMinimumWidth(110);
    keepWheelForScrolling(spin);
    box->setFocusProxy(spin);

    // A slider helps for wide ranges; small counts are quicker with the arrows
    if (zeroText.isEmpty() && field->max - field->min > 12) {
        auto *slider = new QSlider(Qt::Horizontal, box);
        slider->setRange(field->min, field->max);
        slider->setSingleStep(step);
        slider->setPageStep(step * 5);
        slider->setFixedWidth(180);
        slider->setAccessibleName(label);
        keepWheelForScrolling(slider);
        connect(slider, &QSlider::valueChanged, spin, &QSpinBox::setValue);
        connect(spin, &QSpinBox::valueChanged, slider, &QSlider::setValue);
        layout->addWidget(slider);
    }
    layout->addWidget(spin);

    connect(spin, &QSpinBox::valueChanged, this, &OverviewSettingsWidget::onEdited);
    Row &row = addRow(field->key, label, box);
    spin->setAccessibleName(label);
    row.load = [spin, member](const Cfg &cfg) { spin->setValue(cfg.*member); };
    row.store = [spin, member](Cfg &cfg) { cfg.*member = spin->value(); };
    row.isDefault = [member](const Cfg &cfg) { return cfg.*member == Cfg{}.*member; };
    return row;
}

OverviewSettingsWidget::Row &OverviewSettingsWidget::addDecimal(double Cfg::*member, const QString &label, double displayFactor, const QString &suffix, double step, int decimals)
{
    const OverviewConfig::DoubleField *field = nullptr;
    for (const auto &f : OverviewConfig::kDoubleFields) {
        if (f.member == member) {
            field = &f;
        }
    }
    auto *spin = new QDoubleSpinBox(m_form->parentWidget());
    spin->setDecimals(decimals);
    spin->setRange(field->min * displayFactor, field->max * displayFactor);
    spin->setSingleStep(step);
    spin->setSuffix(suffix);
    spin->setMinimumWidth(110);
    keepWheelForScrolling(spin);
    connect(spin, &QDoubleSpinBox::valueChanged, this, &OverviewSettingsWidget::onEdited);
    Row &row = addRow(field->key, label, spin);
    row.load = [spin, member, displayFactor](const Cfg &cfg) { spin->setValue(cfg.*member * displayFactor); };
    row.store = [spin, member, displayFactor](Cfg &cfg) { cfg.*member = spin->value() / displayFactor; };
    row.isDefault = [member](const Cfg &cfg) { return qAbs(cfg.*member - Cfg{}.*member) < 0.0005; };
    return row;
}

OverviewSettingsWidget::Row &OverviewSettingsWidget::addColor(int Cfg::*member, const QString &label)
{
    auto *button = new QPushButton(m_form->parentWidget());
    button->setMinimumWidth(220);
    const auto show = [button](int color) {
        button->setProperty("color", color);
        if (color == OverviewConfig::kSystemColor) {
            button->setText(QStringLiteral("From the color scheme"));
            button->setIcon(QIcon::fromTheme(QStringLiteral("color-management")));
            return;
        }
        const QColor value = QColor::fromRgb(static_cast<QRgb>(color));
        QPixmap swatch(16, 16);
        swatch.fill(value);
        button->setText(value.name().toUpper());
        button->setIcon(QIcon(swatch));
    };
    connect(button, &QPushButton::clicked, this, [this, button, show, label]() {
        const int current = button->property("color").toInt();
        const QColor initial = current == OverviewConfig::kSystemColor ? palette().highlight().color() : QColor::fromRgb(static_cast<QRgb>(current));
        const QColor chosen = QColorDialog::getColor(initial, this, label);
        if (chosen.isValid()) {
            show(static_cast<int>(chosen.rgb() & 0xFFFFFF));
            onEdited();
        }
    });
    Row &row = addRow(optionKey(member), label, button);
    row.searchText += QStringLiteral(" color");
    row.load = [show, member](const Cfg &cfg) { show(cfg.*member); };
    row.store = [button, member](Cfg &cfg) { cfg.*member = button->property("color").toInt(); };
    row.isDefault = [member](const Cfg &cfg) { return cfg.*member == Cfg{}.*member; };
    return row;
}

const char *OverviewSettingsWidget::optionKey(int Cfg::*member)
{
    for (const auto &f : OverviewConfig::kEdgeFields) {
        if (f.member == member) {
            return f.key;
        }
    }
    return intField(member)->key;
}

const OverviewConfig::IntField *OverviewSettingsWidget::intField(int Cfg::*member)
{
    for (const auto &f : OverviewConfig::kIntFields) {
        if (f.member == member) {
            return &f;
        }
    }
    qFatal("Plasma Plus: option missing from the schema");
}

void OverviewSettingsWidget::keepWheelForScrolling(QWidget *widget)
{
    // Scrolling the page must not change a value the pointer happens to pass over
    widget->setFocusPolicy(Qt::StrongFocus);
    widget->installEventFilter(this);
}

bool OverviewSettingsWidget::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() == QEvent::Wheel) {
        auto *widget = qobject_cast<QWidget *>(watched);
        if (widget && !widget->hasFocus()) {
            event->ignore();
            return true;
        }
    }
    return QWidget::eventFilter(watched, event);
}

void OverviewSettingsWidget::addPage(const QString &title, const QString &icon)
{
    auto *scroll = new QScrollArea(m_stack);
    scroll->setWidgetResizable(true);
    scroll->setFrameShape(QFrame::NoFrame);
    scroll->setHorizontalScrollBarPolicy(Qt::ScrollBarAsNeeded);
    auto *content = new QWidget(scroll);
    m_pageLayout = new QVBoxLayout(content);
    m_form = new QFormLayout();
    m_form->setFieldGrowthPolicy(QFormLayout::FieldsStayAtSizeHint);
    m_form->setLabelAlignment(Qt::AlignRight | Qt::AlignVCenter);
    m_form->setFormAlignment(Qt::AlignHCenter | Qt::AlignTop);
    // The form needs a widget as parent for the rows created before it is laid out
    auto *formHost = new QWidget(content);
    formHost->setLayout(m_form);
    m_pageLayout->addWidget(formHost);
    m_pageLayout->addStretch(1);
    scroll->setWidget(content);
    m_stack->addWidget(scroll);

    auto *item = new QListWidgetItem(QIcon::fromTheme(icon), title, m_nav);
    item->setSizeHint(QSize(0, 34));
    m_pages.append(Page{title, item});
}

void OverviewSettingsWidget::addSection(const QString &title)
{
    auto *heading = new QLabel(title, m_form->parentWidget());
    QFont font = heading->font();
    font.setBold(true);
    heading->setFont(font);
    heading->setContentsMargins(0, m_form->rowCount() > 0 ? 18 : 6, 0, 4);
    m_form->addRow(heading);
    m_sections.append(Section{title, m_form, heading});
}

QLabel *OverviewSettingsWidget::addNote(const QString &text)
{
    auto *note = new QLabel(text, m_form->parentWidget());
    note->setWordWrap(true);
    note->setMinimumWidth(320);
    note->setMaximumWidth(460);
    note->setForegroundRole(QPalette::PlaceholderText);
    m_form->addRow(QString(), note);
    m_sections.last().extras.append(note);
    return note;
}

QPushButton *OverviewSettingsWidget::addButton(const QString &text, const QString &icon)
{
    auto *button = new QPushButton(QIcon::fromTheme(icon), text, m_form->parentWidget());
    m_form->addRow(QString(), button);
    m_sections.last().extras.append(button);
    return button;
}

// ---------------------------------------------------------------------------------------------

OverviewSettingsWidget::OverviewSettingsWidget(QWidget *parent)
    : QWidget(parent)
{
    using namespace OverviewConfig;
    const auto tr_ = [](const char *text) { return QString::fromUtf8(text); };
    const QString pct = QStringLiteral(" %");
    const QString px = QStringLiteral(" px");
    const QString ms = QStringLiteral(" ms");

    auto *root = new QHBoxLayout(this);
    root->setContentsMargins(0, 0, 0, 0);

    auto *side = new QVBoxLayout();
    m_search = new QLineEdit(this);
    m_search->setPlaceholderText(tr_("Search settings"));
    m_search->setClearButtonEnabled(true);
    m_search->setObjectName(QStringLiteral("settingsSearch"));
    m_nav = new QListWidget(this);
    m_nav->setObjectName(QStringLiteral("settingsPages"));
    m_nav->setHorizontalScrollBarPolicy(Qt::ScrollBarAlwaysOff);
    m_nav->setIconSize(QSize(22, 22));
    m_advanced = new QCheckBox(tr_("Show advanced options"), this);
    m_advanced->setObjectName(QStringLiteral("showAdvanced"));
    side->addWidget(m_search);
    side->addWidget(m_nav, 1);
    side->addWidget(m_advanced);
    auto *sideHost = new QWidget(this);
    side->setContentsMargins(0, 0, 0, 0);
    sideHost->setLayout(side);
    sideHost->setFixedWidth(205);
    root->addWidget(sideHost);

    m_stack = new QStackedWidget(this);
    m_noResults = new QLabel(tr_("No matching settings"), this);
    m_noResults->setAlignment(Qt::AlignCenter);
    m_noResults->hide();
    root->addWidget(m_stack, 1);
    root->addWidget(m_noResults, 1);

    const QList<Choice> alignH = {{tr_("Center"), AlignCenter}, {tr_("Left"), AlignStart}, {tr_("Right"), AlignEnd}};
    const QList<Choice> alignV = {{tr_("Center"), AlignCenter}, {tr_("Top"), AlignStart}, {tr_("Bottom"), AlignEnd}};

    // --- Setup -------------------------------------------------------------------------------
    addPage(tr_("Setup"), QStringLiteral("configure"));
    buildSetupPage();
    addSection(tr_("Start from a preset"));
    connect(addButton(tr_("GNOME Style"), QStringLiteral("preferences-desktop-virtual")), &QPushButton::clicked, this, [this]() {
        applyPreset([](Cfg &c) {
            c.overviewStyle = StyleWallpaperCards;
            c.dynamicDesktops = true;
            c.showWorkspaceStrip = true;
            c.workspaceStripPosition = StripPosTop;
            c.workspaceStripAlignment = AlignCenter;
            c.showWorkspaceLabels = false;
            c.showWorkspaceStripInApps = true;
            c.showAdjacentPeeks = true;
            c.searchBarPosition = SearchPosTop;
            c.searchBarAlignment = AlignCenter;
            c.searchBarWidthPct = 28;
            c.appGridColumns = 8;
            c.appGridRows = 3;
            c.runningAppClickAction = RunningAppSwitch;
            c.hideDockedAppsInGrid = true;
            c.blurMode = BlurOff;
            c.backgroundTintPct = 350;
            c.cornerRadiusPct = 220;
            c.edgeTopLeft = EdgeOverview;
        });
    });
    connect(addButton(tr_("Minimal"), QStringLiteral("view-visible")), &QPushButton::clicked, this, [this]() {
        applyPreset([](Cfg &c) {
            c.overviewStyle = StyleGlass;
            c.showWorkspaceStrip = false;
            c.showAdjacentPeeks = false;
            c.showStageFrame = false;
            c.showWindowTitles = false;
            c.searchBarPosition = SearchPosHiddenUntilTyping;
        });
    });
    connect(addButton(tr_("Fast and Light"), QStringLiteral("speedometer")), &QPushButton::clicked, this, [this]() {
        applyPreset([](Cfg &c) {
            c.overviewStyle = StyleGlass;
            c.animationMode = AnimationCustom;
            c.animationMs = 140;
            c.animationCurve = CurveSnappy;
            c.blurMode = BlurOff;
            c.showAdjacentPeeks = false;
        });
    });
    addNote(tr_("A preset changes the options it is about and keeps the rest. Nothing is saved until you click Apply."));
    addSection(tr_("Settings file"));
    connect(addButton(tr_("Export Settings…"), QStringLiteral("document-export")), &QPushButton::clicked, this, &OverviewSettingsWidget::exportSettings);
    connect(addButton(tr_("Import Settings…"), QStringLiteral("document-import")), &QPushButton::clicked, this, &OverviewSettingsWidget::importSettings);

    // --- Overview ----------------------------------------------------------------------------
    addPage(tr_("Overview"), QStringLiteral("preferences-system-windows"));
    addSection(tr_("Style"));
    addChoice(&Cfg::overviewStyle, tr_("Desktops look like"),
              {{tr_("Glass over the blurred wallpaper"), StyleGlass}, {tr_("Cards with their wallpaper, as in GNOME"), StyleWallpaperCards}});
    addSection(tr_("Windows"));
    addCheck(&Cfg::showWindowTitles, tr_("Show window titles"));
    addCheck(&Cfg::showWindowCloseButtons, tr_("Show close buttons"));
    addCheck(&Cfg::showMinimizedWindows, tr_("Include minimized windows"));
    addChoice(&Cfg::windowMiddleClickAction, tr_("Middle-clicking a window"),
              {{tr_("Closes it"), MiddleClickClose}, {tr_("Minimizes it"), MiddleClickMinimize}, {tr_("Does nothing"), MiddleClickNothing}});
    addCheck(&Cfg::windowContextMenu, tr_("Right-clicking a window opens a menu"));
    addNumber(&Cfg::windowHeapPadding, tr_("Space between windows"), px, 2);
    addNumber(&Cfg::windowMaxScalePct, tr_("Enlarge small windows up to"), pct, 10).advanced = true;
    addCheck(&Cfg::showStageFrame, tr_("Show a frame behind the windows")).advanced = true;
    addSection(tr_("Background"));
    addChoice(&Cfg::backdropClickAction, tr_("Clicking empty space"),
              {{tr_("Returns to the desktop"), BackdropExitToDesktop},
               {tr_("Goes back one step"), BackdropStepBack},
               {tr_("Does nothing"), BackdropDisabled}});
    addSection(tr_("Dragging windows"));
    addNumber(&Cfg::dragWindowScalePct, tr_("Size while dragging"), pct, 5).advanced = true;
    addNumber(&Cfg::dragWindowOpacityPct, tr_("Opacity while dragging"), pct, 5).advanced = true;

    // --- Desktops ----------------------------------------------------------------------------
    addPage(tr_("Virtual Desktops"), QStringLiteral("preferences-desktop-virtual"));
    addSection(tr_("Arrangement"));
    addChoice(&Cfg::workspaceLayoutMode, tr_("Desktops are arranged"),
              {{tr_("As in the KDE settings"), FollowSystemDesktopGrid},
               {tr_("In one row"), ForceHorizontalWorkspaces},
               {tr_("In one column"), ForceVerticalWorkspaces}});
    connect(addButton(tr_("Open KDE Virtual Desktops Settings…"), QStringLiteral("preferences-desktop-virtual")),
            &QPushButton::clicked, this, []() {
                QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_kwin_virtualdesktops")});
            });
    addSection(tr_("Adding and removing"));
    addCheck(&Cfg::dynamicDesktops, tr_("Always keep one empty desktop at the end"));
    addNote(tr_("As in GNOME: a new desktop appears when the last one gets a window, and empty desktops in between are removed. This also works outside the overview and changes the number of desktops set in KDE."));
    const auto manual = [](const Cfg &c) { return c.showWorkspaceStrip && !c.dynamicDesktops; };
    addCheck(&Cfg::showAddDesktopButton, tr_("Show a button to add a desktop")).enabled = manual;
    addCheck(&Cfg::showRemoveDesktopButtons, tr_("Show buttons to remove desktops")).enabled = manual;
    addCheck(&Cfg::allowDesktopRename, tr_("Rename desktops by double-clicking their name")).enabled = [](const Cfg &c) {
        return c.showWorkspaceStrip && c.showWorkspaceLabels;
    };
    addSection(tr_("Neighboring desktops"));
    addCheck(&Cfg::showAdjacentPeeks, tr_("Show the edges of neighboring desktops"));
    const auto peeks = [](const Cfg &c) { return c.showAdjacentPeeks; };
    addNumber(&Cfg::adjacentPeekSizePct, tr_("Visible width"), pct, 1).enabled = peeks;
    {
        Row &row = addNumber(&Cfg::adjacentPeekOpacityPct, tr_("Opacity"), pct, 5);
        row.enabled = peeks;
        row.advanced = true;
    }
    addNumber(&Cfg::desktopGap, tr_("Space between desktops"), px, 2).advanced = true;
    addSection(tr_("Desktop thumbnails"));
    addCheck(&Cfg::showWorkspaceStrip, tr_("Show thumbnails of all desktops"));
    const auto strip = [](const Cfg &c) { return c.showWorkspaceStrip; };
    addChoice(&Cfg::workspaceStripPosition, tr_("Position"),
              {{tr_("Automatic"), StripPosAuto}, {tr_("Top"), StripPosTop}, {tr_("Bottom"), StripPosBottom},
               {tr_("Left"), StripPosLeft}, {tr_("Right"), StripPosRight}}).enabled = strip;
    addChoice(&Cfg::workspaceStripAlignment, tr_("Alignment"),
              {{tr_("Center"), AlignCenter}, {tr_("Left or top"), AlignStart}, {tr_("Right or bottom"), AlignEnd}}).enabled = strip;
    addNumber(&Cfg::workspaceStripScalePct, tr_("Size"), pct, 5).enabled = strip;
    addCheck(&Cfg::showWorkspaceLabels, tr_("Show desktop names")).enabled = strip;
    addCheck(&Cfg::showWorkspaceStripInApps, tr_("Keep visible in the App Grid")).enabled = strip;
    addCheck(&Cfg::hideStripWhenSingle, tr_("Hide while there is only one desktop")).enabled = strip;
    addCheck(&Cfg::closeOnCurrentDesktopClick, tr_("Clicking the current desktop closes the overview")).enabled = strip;
    addSection(tr_("Mouse wheel"));
    addCheck(&Cfg::overviewWheelSwitchDesktop, tr_("Switch desktops with the mouse wheel"));
    const auto wheel = [](const Cfg &c) { return c.overviewWheelSwitchDesktop; };
    addCheck(&Cfg::invertOverviewWheel, tr_("Reverse the wheel direction")).enabled = wheel;
    {
        Row &row = addNumber(&Cfg::overviewWheelCooldownMs, tr_("Pause between two switches"), ms, 20);
        row.enabled = wheel;
        row.advanced = true;
    }

    // --- App Grid ----------------------------------------------------------------------------
    addPage(tr_("App Grid"), QStringLiteral("view-list-icons"));
    addSection(tr_("Layout"));
    addNumber(&Cfg::appGridColumns, tr_("Columns"), QString(), 1);
    addNumber(&Cfg::appGridRows, tr_("Rows"), QString(), 1);
    addNumber(&Cfg::appGridWidthPct, tr_("Width"), pct, 2);
    addNumber(&Cfg::appGridHeightPct, tr_("Height"), pct, 2);
    addChoice(&Cfg::appGridHAlignment, tr_("Horizontal position"), alignH).advanced = true;
    addChoice(&Cfg::appGridVAlignment, tr_("Vertical position"), alignV).advanced = true;
    addSection(tr_("Icons"));
    addNumber(&Cfg::appGridIconScalePct, tr_("Icon size"), pct, 5);
    addCheck(&Cfg::showAppLabels, tr_("Show application names"));
    const auto labels = [](const Cfg &c) { return c.showAppLabels; };
    addNumber(&Cfg::appLabelScalePct, tr_("Text size"), pct, 5).enabled = labels;
    addNumber(&Cfg::appLabelLines, tr_("Lines per name"), QString(), 1).enabled = labels;
    addNumber(&Cfg::appHoverScalePct, tr_("Size under the pointer"), pct, 1).advanced = true;
    addCheck(&Cfg::showRunningIndicators, tr_("Mark running applications"));
    addCheck(&Cfg::hideDockedAppsInGrid, tr_("Hide applications pinned to the dock"));
    addCheck(&Cfg::appGridFreePlacement, tr_("Allow gaps between icons"));
    addSection(tr_("Pages"));
    addChoice(&Cfg::appGridOrientation, tr_("Pages are arranged"),
              {{tr_("Side by side"), Horizontal}, {tr_("Above each other"), Vertical}});
    addChoice(&Cfg::pageDotsPosition, tr_("Page indicator"),
              {{tr_("Automatic"), DotsPosAuto}, {tr_("Bottom"), DotsPosBottom}, {tr_("Top"), DotsPosTop},
               {tr_("Left"), DotsPosLeft}, {tr_("Right"), DotsPosRight}, {tr_("Hidden"), DotsPosHidden}});
    addCheck(&Cfg::appGridRememberPage, tr_("Open on the last used page"));
    addChoice(&Cfg::appGridScrollAxis, tr_("Scroll direction"),
              {{tr_("Automatic"), AutoScrollAxis}, {tr_("Left and right"), HorizontalScrollAxis}, {tr_("Up and down"), VerticalScrollAxis}}).advanced = true;
    addCheck(&Cfg::invertAppGridWheel, tr_("Reverse the scroll direction")).advanced = true;
    addCheck(&Cfg::appGridWrapPages, tr_("Continue at the first page after the last"));
    addNumber(&Cfg::appGridWheelCooldownMs, tr_("Pause between two page turns"), ms, 20).advanced = true;
    addNumber(&Cfg::dragPageDelayMs, tr_("Page turn delay while dragging"), ms, 20).advanced = true;
    addNumber(&Cfg::dragStartDistance, tr_("Distance before an icon is dragged"), px, 1).advanced = true;
    addSection(tr_("Behavior"));
    addChoice(&Cfg::runningAppClickAction, tr_("Clicking a running application"),
              {{tr_("Switches to its window"), RunningAppSwitch}, {tr_("Starts it again"), RunningAppNewInstance}});
    addNote(tr_("Ctrl+click and middle click always start a new instance."));
    addCheck(&Cfg::closeOnAppGridClick, tr_("Close after starting an application"));
    addCheck(&Cfg::showAppActions, tr_("Offer application actions in the right-click menu"));
    addCheck(&Cfg::showSortPageContextMenu, tr_("Offer \"Sort this page\" in the right-click menu")).advanced = true;
    connect(addButton(tr_("Sort Everything Alphabetically…"), QStringLiteral("view-sort-ascending")),
            &QPushButton::clicked, this, &OverviewSettingsWidget::resetAppGridLayout);

    // --- Folders -----------------------------------------------------------------------------
    addPage(tr_("Folders"), QStringLiteral("folder"));
    addSection(tr_("App Grid folders"));
    addChoice(&Cfg::folderMode, tr_("Create folders by"),
              {{tr_("Dragging or right-clicking"), FoldersDragAndMenu},
               {tr_("Right-clicking only"), FoldersMenuOnly},
               {tr_("Not at all (folders off)"), FoldersDisabled}});
    const auto folders = [](const Cfg &c) { return c.folderMode != FoldersDisabled; };
    addNumber(&Cfg::folderColumns, tr_("Columns"), QString(), 1).enabled = folders;
    addNumber(&Cfg::folderRows, tr_("Rows"), QString(), 1).enabled = folders;
    addNumber(&Cfg::folderIconScalePct, tr_("Icon size"), pct, 5).enabled = folders;
    addChoice(&Cfg::folderPopupPosition, tr_("Folders open"),
              {{tr_("In the center"), FolderPosCenter}, {tr_("Next to their icon"), FolderPosNearIcon}}).enabled = folders;
    addChoice(&Cfg::folderViewMode, tr_("Large folders use"),
              {{tr_("Pages"), FolderPaginated}, {tr_("Scrolling"), FolderScrollable}}).enabled = folders;
    addChoice(&Cfg::folderPreviewGrid, tr_("Preview on the folder icon"),
              {{tr_("4 icons"), 2}, {tr_("9 icons"), 3}}).enabled = folders;
    addCheck(&Cfg::folderAutoName, tr_("Name new folders after their applications")).enabled = folders;
    {
        Row &row = addNumber(&Cfg::folderDimPct, tr_("Dim the grid behind an open folder"), pct, 5);
        row.enabled = folders;
        row.advanced = true;
    }

    // --- Search ------------------------------------------------------------------------------
    addPage(tr_("Search"), QStringLiteral("edit-find"));
    addSection(tr_("Search field"));
    const auto search = [](const Cfg &c) { return c.searchBarPosition != SearchPosDisabled; };
    addChoice(&Cfg::searchBarPosition, tr_("Position"),
              {{tr_("Top"), SearchPosTop}, {tr_("Bottom, above the dock"), SearchPosBottom},
               {tr_("Hidden until you type"), SearchPosHiddenUntilTyping}, {tr_("Search is off"), SearchPosDisabled}});
    addChoice(&Cfg::searchBarAlignment, tr_("Alignment"), alignH).enabled = search;
    addNumber(&Cfg::searchBarWidthPct, tr_("Width"), pct, 1).enabled = search;
    addCheck(&Cfg::typeToSearch, tr_("Start searching as soon as you type")).enabled = [](const Cfg &c) {
        return c.searchBarPosition == SearchPosTop || c.searchBarPosition == SearchPosBottom;
    };
    addSection(tr_("Also search for"));
    addCheck(&Cfg::searchWindows, tr_("Open windows")).enabled = search;
    addCheck(&Cfg::searchSettings, tr_("System Settings pages")).enabled = search;
    addCheck(&Cfg::searchActions, tr_("Application actions, such as \"New Private Window\"")).enabled = search;
    addCheck(&Cfg::searchFiles, tr_("Files")).enabled = search;
    addNote(tr_("Files are found through KDE's file index, which is turned on or off on the File Search page of the KDE settings."));
    addCheck(&Cfg::searchCalculator, tr_("Calculations")).enabled = search;
    addCheck(&Cfg::searchCommands, tr_("Commands")).enabled = search;
    addChoice(&Cfg::searchWebEngine, tr_("Web search"),
              {{tr_("Off"), WebSearchOff}, {QStringLiteral("DuckDuckGo"), WebSearchDuckDuckGo}, {QStringLiteral("Google"), WebSearchGoogle},
               {QStringLiteral("Bing"), WebSearchBing}, {QStringLiteral("Startpage"), WebSearchStartpage}, {QStringLiteral("Brave"), WebSearchBrave}}).enabled = search;
    addNote(tr_("Your text is only sent to the search engine when you open that result."));
    addSection(tr_("Results"));
    addCheck(&Cfg::searchRankByUsage, tr_("Show often used applications first")).enabled = search;
    addCheck(&Cfg::searchFuzzy, tr_("Forgive a typing mistake")).enabled = search;
    addCheck(&Cfg::searchShowDescriptions, tr_("Show descriptions")).enabled = search;
    addCheck(&Cfg::searchHiddenApps, tr_("Find hidden applications")).enabled = search;
    addNumber(&Cfg::searchResultScalePct, tr_("Size"), pct, 5).enabled = search;
    {
        Row &row = addNumber(&Cfg::searchMaxResults, tr_("Maximum number of applications"), QString(), 1, tr_("Unlimited"));
        row.enabled = search;
        row.advanced = true;
    }
    {
        Row &row = addNumber(&Cfg::searchSectionLimit, tr_("Maximum for each other kind"), QString(), 1);
        row.enabled = search;
        row.advanced = true;
    }

    // --- Panels ------------------------------------------------------------------------------
    addPage(tr_("Panels and Dock"), QStringLiteral("preferences-desktop-plasma-theme"));
    addSection(tr_("Visibility"));
    addChoice(&Cfg::systemPanelsMode, tr_("Show in Overview and App Grid"),
              {{tr_("All panels"), TopAndDock}, {tr_("All except the bottom panel"), TopOnly},
               {tr_("Only the bottom panel"), DockOnly}, {tr_("No panels"), NoPanels}});
    addSection(tr_("Clicking"));
    const QList<Choice> clicks = {{tr_("Opens what you clicked"), PanelClickOpen},
                                  {tr_("Only closes the overview"), PanelClickLeave},
                                  {tr_("Does nothing"), PanelClickNothing}};
    addChoice(&Cfg::dockClickAction, tr_("Clicking the bottom panel or dock"), clicks).enabled = [](const Cfg &c) {
        return c.systemPanelsMode == TopAndDock || c.systemPanelsMode == DockOnly;
    };
    addChoice(&Cfg::panelClickAction, tr_("Clicking other panels"), clicks).enabled = [](const Cfg &c) {
        return c.systemPanelsMode == TopAndDock || c.systemPanelsMode == TopOnly;
    };
    const auto opens = [](const Cfg &c) {
        return c.systemPanelsMode != NoPanels && (c.dockClickAction == PanelClickOpen || c.panelClickAction == PanelClickOpen);
    };
    addCheck(&Cfg::panelForwardOtherButtons, tr_("Also for right and middle clicks")).enabled = opens;
    addNumber(&Cfg::panelClickCloseMs, tr_("Closing animation after a click"), ms, 20).enabled = opens;
    addNote(tr_("KWin sends no clicks to panels while the overview is open, so it closes first and the click is repeated. A shorter animation opens the clicked item sooner."));

    // --- Keyboard ----------------------------------------------------------------------------
    addPage(tr_("Keyboard"), QStringLiteral("input-keyboard"));
    addSection(tr_("Meta key"));
    addChoice(&Cfg::metaAction, tr_("Pressing Meta opens"),
              {{tr_("Overview"), MetaOpensOverview}, {tr_("App Grid"), MetaOpensAppGrid}});
    addCheck(&Cfg::doubleTapMetaApps, tr_("Pressing it twice opens the other view"));
    {
        Row &row = addNumber(&Cfg::doubleTapMs, tr_("Time for the second press"), ms, 10, tr_("System default"));
        row.enabled = [](const Cfg &c) { return c.doubleTapMetaApps; };
        row.advanced = true;
    }
    addCheck(&Cfg::closeOnMetaNumber, tr_("Close when opening a dock application with Meta+Number"));
    addSection(tr_("Arrow keys"));
    addCheck(&Cfg::keyboardNavigation, tr_("Select windows and applications with the arrow keys"));
    addNote(tr_("Enter opens the selection and Delete closes a selected window. Page Up and Page Down turn App Grid pages, or switch desktops in the overview."));
    addSection(tr_("Shortcuts"));
    connect(addButton(tr_("Open KDE Shortcut Settings…"), QStringLiteral("preferences-desktop-keyboard-shortcut")),
            &QPushButton::clicked, this, []() {
                QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_keys")});
            });
    addNote(tr_("Look for \"Toggle Plasma Plus Overview\" and \"Toggle Plasma Plus App Grid\" under KWin."));

    // --- Screen edges ------------------------------------------------------------------------
    addPage(tr_("Screen Edges"), QStringLiteral("preferences-desktop-gestures-screenedges"));
    const QList<Choice> edgeActions = {{tr_("Nothing"), EdgeNothing}, {tr_("Overview"), EdgeOverview}, {tr_("App Grid"), EdgeAppGrid}};
    addSection(tr_("Push the pointer into a corner"));
    addChoice(&Cfg::edgeTopLeft, tr_("Top left"), edgeActions);
    addChoice(&Cfg::edgeTopRight, tr_("Top right"), edgeActions);
    addChoice(&Cfg::edgeBottomLeft, tr_("Bottom left"), edgeActions);
    addChoice(&Cfg::edgeBottomRight, tr_("Bottom right"), edgeActions);
    addSection(tr_("Push the pointer against an edge"));
    addChoice(&Cfg::edgeTop, tr_("Top edge"), edgeActions);
    addChoice(&Cfg::edgeBottom, tr_("Bottom edge"), edgeActions);
    addChoice(&Cfg::edgeLeft, tr_("Left edge"), edgeActions);
    addChoice(&Cfg::edgeRight, tr_("Right edge"), edgeActions);
    addNote(tr_("Overview can also be chosen on KDE's own Screen Edges page, where it is listed as \"Plasma Plus\". An action set there for the same corner comes first. The delay is set there too."));
    connect(addButton(tr_("Open KDE Screen Edges Settings…"), QStringLiteral("preferences-desktop-gestures-screenedges")),
            &QPushButton::clicked, this, []() {
                QProcess::startDetached(QStringLiteral("systemsettings"), {QStringLiteral("kcm_kwinscreenedges")});
            });

    // --- Touchpad ----------------------------------------------------------------------------
    addPage(tr_("Touchpad"), QStringLiteral("input-touchpad"));
    const QList<Choice> actions = {
        {tr_("Nothing"), Disabled},
        {tr_("One step up (Desktop → Overview → App Grid)"), StageAdvance},
        {tr_("One step down (App Grid → Overview → Desktop)"), StageRetreat},
        {tr_("Open Overview"), OverviewOpen},
        {tr_("Close Overview"), OverviewClose},
        {tr_("Toggle Overview"), OverviewToggle},
        {tr_("Open App Grid"), AppsOpen},
        {tr_("Close App Grid"), AppsClose},
        {tr_("Toggle App Grid"), AppsToggle},
        {tr_("Next desktop"), NextDesktop},
        {tr_("Previous desktop"), PrevDesktop},
    };
    addSection(tr_("Three fingers"));
    addChoice(&Cfg::swipe3Up, tr_("Swipe up"), actions);
    addChoice(&Cfg::swipe3Down, tr_("Swipe down"), actions);
    addChoice(&Cfg::swipe3Left, tr_("Swipe left"), actions);
    addChoice(&Cfg::swipe3Right, tr_("Swipe right"), actions);
    addSection(tr_("Four fingers"));
    addChoice(&Cfg::swipe4Up, tr_("Swipe up"), actions);
    addChoice(&Cfg::swipe4Down, tr_("Swipe down"), actions);
    addChoice(&Cfg::swipe4Left, tr_("Swipe left"), actions);
    addChoice(&Cfg::swipe4Right, tr_("Swipe right"), actions);
    addNote(tr_("KWin already switches desktops when you swipe left or right. Keep those on \"Nothing\" unless you want to replace that."));
    addSection(tr_("Feel"));
    addDecimal(&Cfg::swipeGain, tr_("Sensitivity"), 100.0, pct, 5.0, 0);
    addDecimal(&Cfg::swipeCommitThreshold, tr_("Distance needed to finish a swipe"), 100.0, pct, 1.0, 0).advanced = true;
    addDecimal(&Cfg::swipeVelocityThreshold, tr_("Speed that counts as a flick"), 1.0, QString(), 0.05, 2).advanced = true;
    addDecimal(&Cfg::swipeDeadzone, tr_("Ignored movement at the start"), 100.0, pct, 1.0, 0).advanced = true;
    addNumber(&Cfg::swipeCooldownMs, tr_("Pause between two swipes"), ms, 10).advanced = true;

    // --- Appearance --------------------------------------------------------------------------
    addPage(tr_("Appearance"), QStringLiteral("preferences-desktop-color"));
    addSection(tr_("Animations"));
    addChoice(&Cfg::animationMode, tr_("Speed"),
              {{tr_("As in the KDE settings"), AnimationFollowSystem}, {tr_("Custom"), AnimationCustom}});
    addNumber(&Cfg::animationMs, tr_("Duration"), ms, 10).enabled = [](const Cfg &c) { return c.animationMode == AnimationCustom; };
    addChoice(&Cfg::animationCurve, tr_("Movement"),
              {{tr_("Standard"), CurveStandard}, {tr_("Snappy"), CurveSnappy}, {tr_("Soft"), CurveSoft}, {tr_("Gentle"), CurveGentle}, {tr_("Even"), CurveLinear}});
    addNumber(&Cfg::desktopSwitchAnimPct, tr_("Switching desktops, relative to that"), pct, 10).advanced = true;
    addNumber(&Cfg::appGridAnimPct, tr_("Opening the App Grid, relative to that"), pct, 10).advanced = true;
    addSection(tr_("Colors"));
    addColor(&Cfg::accentColor, tr_("Accent"));
    addColor(&Cfg::backgroundColor, tr_("Background tint color"));
    addSection(tr_("Background"));
    addChoice(&Cfg::blurMode, tr_("Wallpaper blur"),
              {{tr_("As in the KWin blur effect"), BlurFollowKWin}, {tr_("Custom"), BlurCustom}, {tr_("Off"), BlurOff}});
    addNumber(&Cfg::blurStrengthPct, tr_("Blur strength"), pct, 5).enabled = [](const Cfg &c) { return c.blurMode == BlurCustom; };
    addNumber(&Cfg::backgroundTintPct, tr_("Strength of the tint"), pct, 10);
    addNumber(&Cfg::backgroundBrightnessPct, tr_("Wallpaper brightness"), pct, 5).advanced = true;
    addNumber(&Cfg::backgroundSaturationPct, tr_("Wallpaper color intensity"), pct, 5).advanced = true;
    addSection(tr_("Surfaces"));
    addNumber(&Cfg::surfaceOpacityPct, tr_("Opacity"), pct, 5);
    addNumber(&Cfg::borderOpacityPct, tr_("Borders"), pct, 10).advanced = true;
    addNumber(&Cfg::cornerRadiusPct, tr_("Corner rounding"), pct, 10);
    addNote(tr_("Everything else follows your Plasma color scheme and fonts."));

    // Every option must be reachable here
    QStringList keys;
    for (const Row &row : std::as_const(m_rows)) {
        keys.append(row.key);
    }
    setProperty("optionKeys", keys);

    connect(m_nav, &QListWidget::currentRowChanged, this, [this](int row) {
        if (row >= 0) {
            m_stack->setCurrentIndex(row);
        }
    });
    connect(m_search, &QLineEdit::textChanged, this, &OverviewSettingsWidget::updateVisibility);
    KConfigGroup uiState(KSharedConfig::openStateConfig(), QStringLiteral("PlasmaPlusSettings"));
    m_advanced->setChecked(uiState.readEntry("ShowAdvanced", false));
    connect(m_advanced, &QCheckBox::toggled, this, [this](bool on) {
        KConfigGroup state(KSharedConfig::openStateConfig(), QStringLiteral("PlasmaPlusSettings"));
        state.writeEntry("ShowAdvanced", on);
        updateVisibility();
    });

    setConfig(Cfg{});
    refreshIntegrationStatus();
    updateVisibility();
    m_nav->setCurrentRow(m_setupComplete ? 1 : 0);
    setMinimumSize(700, 460);
}

void OverviewSettingsWidget::buildSetupPage()
{
    auto *host = new QWidget(m_stack);
    auto *layout = new QVBoxLayout(host);
    layout->setContentsMargins(12, 12, 12, 0);

    m_statusTitle = new QLabel(host);
    m_statusTitle->setObjectName(QStringLiteral("integrationStatusLabel"));
    QFont font = m_statusTitle->font();
    font.setPointSizeF(font.pointSizeF() * 1.35);
    m_statusTitle->setFont(font);
    layout->addWidget(m_statusTitle);
    layout->addSpacing(8);

    const auto addCheckLine = [&](const QString &good, const QString &bad) {
        auto *line = new QHBoxLayout();
        auto *icon = new QLabel(host);
        icon->setFixedSize(20, 20);
        line->addWidget(icon);
        auto *text = new QLabel(host);
        line->addWidget(text);
        line->addStretch(1);
        layout->addLayout(line);
        return CheckLine{icon, text, good, bad};
    };
    m_checkEffect = addCheckLine(QStringLiteral("Turned on in KWin"), QStringLiteral("Not turned on in KWin"));
    m_checkMeta = addCheckLine(QStringLiteral("Opens with the Meta key"), QStringLiteral("The Meta key does something else"));
    m_checkConflicts = addCheckLine(QStringLiteral("No conflicts with KWin's own effects"), QStringLiteral("KWin's own Overview, Present Windows or Zoom effect is still on and can get in the way"));
    layout->addSpacing(12);

    auto *buttons = new QHBoxLayout();
    m_applyQuickSetupBtn = new QPushButton(QIcon::fromTheme(QStringLiteral("dialog-ok-apply")), QStringLiteral("Set Up Automatically"), host);
    m_applyQuickSetupBtn->setObjectName(QStringLiteral("applyQuickSetupButton"));
    m_restoreStockBtn = new QPushButton(QIcon::fromTheme(QStringLiteral("edit-undo")), QStringLiteral("Turn Off and Undo Setup"), host);
    m_restoreStockBtn->setObjectName(QStringLiteral("restoreStockDefaultsButton"));
    buttons->addWidget(m_applyQuickSetupBtn);
    buttons->addWidget(m_restoreStockBtn);
    buttons->addStretch(1);
    layout->addLayout(buttons);

    auto *note = new QLabel(QStringLiteral("Both buttons work immediately. Undoing puts back only the effects and shortcuts that the setup changed; your other KDE settings stay as they are."), host);
    note->setWordWrap(true);
    note->setForegroundRole(QPalette::PlaceholderText);
    layout->addSpacing(4);
    layout->addWidget(note);

    m_pageLayout->insertWidget(0, host);
    connect(m_applyQuickSetupBtn, &QPushButton::clicked, this, &OverviewSettingsWidget::applyQuickSetup);
    connect(m_restoreStockBtn, &QPushButton::clicked, this, &OverviewSettingsWidget::restoreStockDefaults);
}

void OverviewSettingsWidget::resetAppGridLayout()
{
    if (QMessageBox::question(this, QStringLiteral("Sort Everything Alphabetically"),
                              QStringLiteral("This removes all App Grid folders and your own arrangement, right away. It cannot be undone."),
                              QMessageBox::Yes | QMessageBox::Cancel, QMessageBox::Cancel) != QMessageBox::Yes) {
        return;
    }
    QFile::remove(QDir::homePath() + QLatin1String(PlasmaPlusBrand::kLayoutRelPath));
    callKWinEffectsMethod(QStringLiteral("reconfigureEffect"), QString::fromLatin1(PlasmaPlusBrand::kEffectId));
    emitPlasmaPlusReloadSignal();
}

void OverviewSettingsWidget::applyPreset(const std::function<void(Cfg &)> &change)
{
    Cfg cfg = config();
    change(cfg);
    setConfig(cfg);
    Q_EMIT changed();
}

void OverviewSettingsWidget::exportSettings()
{
    const QString path = QFileDialog::getSaveFileName(this, QStringLiteral("Export Settings"),
                                                      QDir::homePath() + QStringLiteral("/plasma-plus-settings.conf"),
                                                      QStringLiteral("Plasma Plus settings (*.conf)"));
    if (path.isEmpty()) {
        return;
    }
    // Start from an empty file: KConfig would keep whatever else the chosen file contains
    if (QFileInfo::exists(path) && !QFile::remove(path)) {
        QMessageBox::warning(this, QStringLiteral("Export Settings"), QStringLiteral("Cannot replace %1.").arg(path));
        return;
    }
    KConfig file(path, KConfig::SimpleConfig);
    KConfigGroup group(&file, QString::fromLatin1(PlasmaPlusBrand::kEffectConfigGroup));
    OverviewConfig::saveOverviewConfig(group, config());
    if (!file.sync()) {
        QMessageBox::warning(this, QStringLiteral("Export Settings"), QStringLiteral("Cannot write %1.").arg(path));
    }
}

void OverviewSettingsWidget::importSettings()
{
    const QString path = QFileDialog::getOpenFileName(this, QStringLiteral("Import Settings"), QDir::homePath(),
                                                      QStringLiteral("Plasma Plus settings (*.conf);;All files (*)"));
    if (path.isEmpty()) {
        return;
    }
    const KConfig file(path, KConfig::SimpleConfig);
    const KConfigGroup group = file.group(QString::fromLatin1(PlasmaPlusBrand::kEffectConfigGroup));
    if (!group.exists()) {
        QMessageBox::warning(this, QStringLiteral("Import Settings"), QStringLiteral("%1 does not contain Plasma Plus settings.").arg(path));
        return;
    }
    setConfig(OverviewConfig::loadOverviewConfig(group));
    Q_EMIT changed();
}

void OverviewSettingsWidget::updateVisibility()
{
    const QStringList words = m_search->text().toLower().split(QLatin1Char(' '), Qt::SkipEmptyParts);
    const bool searching = !words.isEmpty();
    QList<bool> pageHasRows(m_pages.size(), false);
    QList<bool> sectionHasRows(m_sections.size(), false);

    for (const Row &row : std::as_const(m_rows)) {
        const bool matches = std::all_of(words.cbegin(), words.cend(), [&row](const QString &word) {
            return row.searchText.contains(word);
        });
        // A search also finds advanced options; changed ones are always shown
        const bool visible = searching ? matches : (!row.advanced || m_advanced->isChecked() || row.changed);
        row.form->setRowVisible(row.line, visible);
        pageHasRows[row.page] = pageHasRows.at(row.page) || visible;
        sectionHasRows[row.section] = sectionHasRows.at(row.section) || visible;
    }
    for (int i = 0; i < m_sections.size(); ++i) {
        const Section &section = m_sections.at(i);
        bool visible = sectionHasRows.at(i);
        if (!visible && !searching) {
            visible = !std::any_of(m_rows.cbegin(), m_rows.cend(), [i](const Row &row) { return row.section == i; });
        }
        section.form->setRowVisible(section.heading, visible);
        for (QWidget *extra : section.extras) {
            section.form->setRowVisible(extra, visible && !searching);
        }
    }

    int firstMatch = -1;
    for (int i = 0; i < m_pages.size(); ++i) {
        const bool visible = !searching || pageHasRows.at(i);
        m_pages.at(i).item->setHidden(!visible);
        if (visible && firstMatch < 0) {
            firstMatch = i;
        }
    }
    m_stack->setVisible(firstMatch >= 0);
    m_noResults->setVisible(firstMatch < 0);
    if (firstMatch >= 0 && (m_nav->currentRow() < 0 || m_nav->currentItem()->isHidden())) {
        m_nav->setCurrentRow(firstMatch);
    }
}

void OverviewSettingsWidget::updateRowStates()
{
    const Cfg cfg = config();
    for (Row &row : m_rows) {
        row.changed = !row.isDefault(cfg);
        row.reset->setVisible(row.changed);
        const bool enabled = !row.enabled || row.enabled(cfg);
        row.field->setEnabled(enabled);
        if (QWidget *label = row.form->labelForField(row.line)) {
            label->setEnabled(enabled);
        }
    }
}

void OverviewSettingsWidget::onEdited()
{
    if (m_updating) {
        return;
    }
    updateRowStates();
    Q_EMIT changed();
}

void OverviewSettingsWidget::setConfig(const Cfg &rawCfg)
{
    m_base = OverviewConfig::clampOverviewConfig(rawCfg);
    m_updating = true;
    for (const Row &row : std::as_const(m_rows)) {
        row.load(m_base);
    }
    m_updating = false;
    updateRowStates();
    updateVisibility();
}

Cfg OverviewSettingsWidget::config() const
{
    Cfg cfg = m_base;
    for (const Row &row : m_rows) {
        row.store(cfg);
    }
    return OverviewConfig::clampOverviewConfig(cfg);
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

    // Machine-readable summary, also used by scripts/verify-kwin-runtime.sh
    QString status = QStringLiteral("Effect enabled: %1  |  Conflicting effects disabled: %2  |  Standalone Meta bound: %3")
                         .arg(effectEnabled ? QStringLiteral("Yes") : QStringLiteral("No"),
                              conflictsDisabled ? QStringLiteral("Yes") : QStringLiteral("No"),
                              metaBound ? QStringLiteral("Yes") : QStringLiteral("No"));
    if (hasBackup) {
        status += QStringLiteral("  |  Backup: Ready");
    }
    m_statusTitle->setProperty("status", status);

    const bool complete = effectEnabled && conflictsDisabled && metaBound;
    m_statusTitle->setText(complete ? QStringLiteral("Plasma Plus is set up")
                                    : (effectEnabled ? QStringLiteral("Plasma Plus is on, but setup is not finished")
                                                     : QStringLiteral("Plasma Plus is turned off")));
    const auto setCheck = [](const CheckLine &line, bool ok) {
        QLabel *icon = line.icon;
        line.text->setText(ok ? line.good : line.bad);
        const QIcon image = QIcon::fromTheme(ok ? QStringLiteral("emblem-ok-symbolic") : QStringLiteral("emblem-important-symbolic"),
                                             icon->style()->standardIcon(ok ? QStyle::SP_DialogApplyButton : QStyle::SP_MessageBoxWarning));
        icon->setPixmap(image.pixmap(16, 16));
    };
    setCheck(m_checkEffect, effectEnabled);
    setCheck(m_checkMeta, metaBound);
    setCheck(m_checkConflicts, conflictsDisabled);

    m_applyQuickSetupBtn->setEnabled(!complete);
    m_restoreStockBtn->setEnabled(hasBackup);
    m_setupComplete = complete;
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
