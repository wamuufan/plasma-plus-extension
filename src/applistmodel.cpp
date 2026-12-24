#include "applistmodel.h"
#include "brand.h"

#include <KConfigGroup>
#include <KSharedConfig>
#include <KShell>
#include <QCollator>
#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusVariant>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPointer>
#include <QProcess>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTextStream>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>
#include <QUuid>
#include <QXmlStreamReader>
#include <algorithm>
#include <filesystem>
#include <limits>
#include <memory>
#include <system_error>

// The unit tests point this at an empty location so the host's Flatpak apps stay out of them
#ifndef PLASMAPLUS_SYSTEM_FLATPAK_APPS_DIR
#define PLASMAPLUS_SYSTEM_FLATPAK_APPS_DIR "/var/lib/flatpak/exports/share/applications"
#endif

// D-Bus types for org.freedesktop.systemd1.Manager.StartTransientUnit: a(sv) and a(sa(sv))
struct SystemdProperty {
    QString name;
    QDBusVariant value;
};
struct SystemdAuxUnit {
    QString name;
    QList<SystemdProperty> properties;
};
Q_DECLARE_METATYPE(SystemdProperty)
Q_DECLARE_METATYPE(SystemdAuxUnit)

static QDBusArgument &operator<<(QDBusArgument &arg, const SystemdProperty &prop)
{
    arg.beginStructure();
    arg << prop.name << prop.value;
    arg.endStructure();
    return arg;
}

static const QDBusArgument &operator>>(const QDBusArgument &arg, SystemdProperty &prop)
{
    arg.beginStructure();
    arg >> prop.name >> prop.value;
    arg.endStructure();
    return arg;
}

static QDBusArgument &operator<<(QDBusArgument &arg, const SystemdAuxUnit &unit)
{
    arg.beginStructure();
    arg << unit.name << unit.properties;
    arg.endStructure();
    return arg;
}

static const QDBusArgument &operator>>(const QDBusArgument &arg, SystemdAuxUnit &unit)
{
    arg.beginStructure();
    arg >> unit.name >> unit.properties;
    arg.endStructure();
    return arg;
}

namespace {
// Escape a desktop ID for use inside a systemd unit name (same rules as systemd-escape)
QString escapeUnitName(const QString &input)
{
    QString out;
    const QByteArray bytes = input.toUtf8();
    for (int i = 0; i < bytes.size(); ++i) {
        const unsigned char c = static_cast<unsigned char>(bytes.at(i));
        const bool plain = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
            || c == ':' || c == '_' || (c == '.' && i > 0);
        if (plain) {
            out.append(QLatin1Char(static_cast<char>(c)));
        } else {
            out.append(QStringLiteral("\\x%1").arg(static_cast<int>(c), 2, 16, QLatin1Char('0')));
        }
    }
    return out;
}

// Processes started here are children of kwin_wayland and would share its systemd cgroup, so a
// compositor restart could take them down. Move each one into its own app scope, as Plasma does.
// Best effort: without a systemd user manager the call just fails and the app keeps running.
void moveToAppScope(qint64 pid, const QString &desktopId)
{
    if (pid <= 0) {
        return;
    }
    static const bool registered = []() {
        qDBusRegisterMetaType<SystemdProperty>();
        qDBusRegisterMetaType<QList<SystemdProperty>>();
        qDBusRegisterMetaType<SystemdAuxUnit>();
        qDBusRegisterMetaType<QList<SystemdAuxUnit>>();
        return true;
    }();
    Q_UNUSED(registered);

    QString appId = desktopId;
    if (appId.endsWith(QLatin1String(".desktop"))) {
        appId.chop(8);
    }
    const QString unitName = QStringLiteral("app-%1-%2.scope")
                                 .arg(escapeUnitName(appId), QUuid::createUuid().toString(QUuid::Id128));
    const QList<SystemdProperty> properties = {
        {QStringLiteral("PIDs"), QDBusVariant(QVariant::fromValue(QList<uint>{static_cast<uint>(pid)}))},
        {QStringLiteral("Slice"), QDBusVariant(QStringLiteral("app.slice"))},
        {QStringLiteral("CollectMode"), QDBusVariant(QStringLiteral("inactive-or-failed"))},
    };

    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.systemd1"),
        QStringLiteral("/org/freedesktop/systemd1"),
        QStringLiteral("org.freedesktop.systemd1.Manager"),
        QStringLiteral("StartTransientUnit"));
    msg.setAutoStartService(false);
    msg << unitName << QStringLiteral("fail")
        << QVariant::fromValue(properties)
        << QVariant::fromValue(QList<SystemdAuxUnit>{});
    QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
}

QString appletsConfigPath()
{
    return QDir::homePath() + QStringLiteral("/.config/plasma-org.kde.plasma.desktop-appletsrc");
}

QString menusConfigDirPath()
{
    QString configRoot = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    if (configRoot.isEmpty()) {
        configRoot = QDir::homePath() + QStringLiteral("/.config");
    }
    return configRoot + QStringLiteral("/menus");
}

QString kmenueditMenuPath()
{
    return menusConfigDirPath() + QStringLiteral("/applications-kmenuedit.menu");
}

QString foldForSearch(const QString &input, const QLocale &locale)
{
    QString s = locale.toLower(input);
    s.remove(QChar(0x0307)); // Remove combining dot above from U+0130 -> i + U+0307
    return s;
}

void appendLocaleVariants(const QString &rawLocale, QStringList &out)
{
    const QString trimmed = rawLocale.trimmed();
    if (trimmed.isEmpty() || trimmed == QLatin1String("C") || trimmed == QLatin1String("POSIX")
        || trimmed.startsWith(QLatin1String("C."))) {
        return;
    }

    const int atIdx = trimmed.indexOf(QLatin1Char('@'));
    QString base = (atIdx >= 0) ? trimmed.left(atIdx) : trimmed;
    const QString modifier = (atIdx >= 0) ? trimmed.mid(atIdx) : QString();

    const int dotIdx = base.indexOf(QLatin1Char('.'));
    if (dotIdx >= 0) {
        base = base.left(dotIdx);
    }
    if (base.isEmpty() || base == QLatin1String("C") || base == QLatin1String("POSIX")) {
        return;
    }

    const int underIdx = base.indexOf(QLatin1Char('_'));
    const QString lang = (underIdx > 0) ? base.left(underIdx) : QString();

    const auto addUnique = [&out](const QString &tag) {
        if (!tag.isEmpty() && !out.contains(tag)) {
            out.append(tag);
        }
    };

    // Priority per XDG Desktop Entry Specification: lang_COUNTRY@MODIFIER, lang_COUNTRY, lang@MODIFIER, lang
    if (!modifier.isEmpty()) {
        addUnique(base + modifier);
    }
    addUnique(base);
    if (!lang.isEmpty()) {
        if (!modifier.isEmpty()) {
            addUnique(lang + modifier);
        }
        addUnique(lang);
    }
}

void resolvePlasmaLocalePrefs(QStringList &outPrefs, QLocale &outActiveLocale)
{
    outPrefs.clear();

    const KSharedConfig::Ptr localeCfg = KSharedConfig::openConfig(QStringLiteral("plasma-localerc"));
    if (localeCfg) {
        localeCfg->reparseConfiguration();
        const KConfigGroup translations = localeCfg->group(QStringLiteral("Translations"));
        const QString plasmaLanguages = translations.readEntry(QStringLiteral("LANGUAGE"), QString());
        if (!plasmaLanguages.isEmpty()) {
            const QStringList parts = plasmaLanguages.split(QLatin1Char(':'), Qt::SkipEmptyParts);
            for (const QString &part : parts) {
                appendLocaleVariants(part, outPrefs);
            }
        }
        const KConfigGroup formats = localeCfg->group(QStringLiteral("Formats"));
        const QString plasmaLang = formats.readEntry(QStringLiteral("LANG"), QString());
        if (!plasmaLang.isEmpty()) {
            appendLocaleVariants(plasmaLang, outPrefs);
        }
    }

    const QString envLanguage = qEnvironmentVariable("LANGUAGE");
    if (!envLanguage.isEmpty()) {
        const QStringList parts = envLanguage.split(QLatin1Char(':'), Qt::SkipEmptyParts);
        for (const QString &part : parts) {
            appendLocaleVariants(part, outPrefs);
        }
    }
    appendLocaleVariants(qEnvironmentVariable("LC_ALL"), outPrefs);
    appendLocaleVariants(qEnvironmentVariable("LC_MESSAGES"), outPrefs);
    appendLocaleVariants(qEnvironmentVariable("LANG"), outPrefs);
    appendLocaleVariants(QLocale::system().name(), outPrefs);

    if (!outPrefs.isEmpty()) {
        outActiveLocale = QLocale(outPrefs.first());
    } else {
        outActiveLocale = QLocale::system();
    }
}
} // namespace

AppListModel::AppListModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_watcher(new QFileSystemWatcher(this))
    , m_reloadTimer(new QTimer(this))
    , m_hiddenAppsTimer(new QTimer(this))
{
    m_reloadTimer->setSingleShot(true);
    m_reloadTimer->setInterval(250);
    connect(m_reloadTimer, &QTimer::timeout, this, &AppListModel::reloadAsync);

    m_hiddenAppsTimer->setSingleShot(true);
    m_hiddenAppsTimer->setInterval(250);
    connect(m_hiddenAppsTimer, &QTimer::timeout, this, &AppListModel::refreshHiddenApps);

    // The owner applies the grid settings first and then calls reload(). Loading here would
    // paginate a saved layout with the default page size and scramble larger grids.
    setupWatchers();
}

void AppListModel::ensureConfigWatch()
{
    if (!m_watcher) {
        return;
    }
    const QString appletsRc = appletsConfigPath();
    if (QFileInfo::exists(appletsRc) && !m_watcher->files().contains(appletsRc)) {
        m_watcher->addPath(appletsRc);
    }
    const QString kmenueditMenu = kmenueditMenuPath();
    if (QFileInfo::exists(kmenueditMenu) && !m_watcher->files().contains(kmenueditMenu)) {
        m_watcher->addPath(kmenueditMenu);
    }
    const QString menusDir = menusConfigDirPath();
    if (QDir(menusDir).exists() && !m_watcher->directories().contains(menusDir)) {
        m_watcher->addPath(menusDir);
    }
}

void AppListModel::setupWatchers()
{
    const QString home = QDir::homePath();
    const QStringList watchDirs = {
        QStringLiteral("/usr/share/applications"),
        QStringLiteral(PLASMAPLUS_SYSTEM_FLATPAK_APPS_DIR),
        home + QStringLiteral("/.local/share/applications"),
        home + QStringLiteral("/.local/share/flatpak/exports/share/applications"),
        menusConfigDirPath(),
    };
    for (const QString &dirPath : watchDirs) {
        if (QDir(dirPath).exists()) {
            m_watcher->addPath(dirPath);
        }
    }

    ensureConfigWatch();

    connect(m_watcher, &QFileSystemWatcher::directoryChanged, this, [this](const QString &path) {
        if (path == menusConfigDirPath()) {
            ensureConfigWatch();
            m_hiddenAppsTimer->start();
        } else {
            m_reloadTimer->start();
        }
    });
    connect(m_watcher, &QFileSystemWatcher::fileChanged, this, [this](const QString &) {
        // Re-add watched config file because atomic saves replace its inode.
        // Panel and menu edits only change which apps are hidden, so no .desktop rescan is needed.
        ensureConfigWatch();
        m_hiddenAppsTimer->start();
    });
}

int AppListModel::rowCount(const QModelIndex &parent) const
{
    if (parent.isValid()) {
        return 0;
    }
    return m_filteredIndices.size();
}

QVariant AppListModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filteredIndices.size()) {
        return {};
    }
    const AppEntry &entry = m_allApps.at(m_filteredIndices.at(index.row()));
    switch (role) {
    case Qt::DisplayRole:
    case NameRole:
        return entry.name;
    case GenericNameRole:
        return entry.genericName;
    case CommentRole:
        return entry.comment;
    case Qt::DecorationRole:
    case IconNameRole:
        return entry.iconName;
    case ExecRole:
        return entry.execLine;
    case AppIdRole:
        return entry.id;
    default:
        return {};
    }
}

QHash<int, QByteArray> AppListModel::roleNames() const
{
    return {
        {NameRole, "name"},
        {GenericNameRole, "genericName"},
        {CommentRole, "comment"},
        {IconNameRole, "iconName"},
        {ExecRole, "execLine"},
        {AppIdRole, "appId"},
    };
}

void AppListModel::setFilterText(const QString &text)
{
    if (m_filterText == text) {
        return;
    }
    m_filterText = text;
    Q_EMIT filterTextChanged();
    rebuildFiltered();
}

void AppListModel::setSearchOptions(int maxResults, bool includeHidden)
{
    if (m_searchMaxResults == maxResults && m_searchHiddenApps == includeHidden) {
        return;
    }
    m_searchMaxResults = maxResults;
    m_searchHiddenApps = includeHidden;
    if (!m_filterText.isEmpty()) {
        rebuildFiltered();
    }
}

void AppListModel::setHideDockedApps(bool hide)
{
    if (m_hideDockedApps == hide) {
        return;
    }
    m_hideDockedApps = hide;
    loadDockedAppIds();
    relayout();
}

void AppListModel::setMaxItemsPerPage(int count)
{
    const int clamped = qMax(1, count);
    if (m_maxItemsPerPage == clamped) {
        return;
    }
    m_maxItemsPerPage = clamped;
    relayout();
}

void AppListModel::setFreePlacement(bool free)
{
    if (m_freePlacement == free) {
        return;
    }
    m_freePlacement = free;
    relayout();
}

void AppListModel::setFoldersDisabled(bool disabled)
{
    if (m_foldersDisabled == disabled) {
        return;
    }
    m_foldersDisabled = disabled;
    relayout();
}

void AppListModel::relayout()
{
    // Re-paginate from the saved layout, not from pages already split for the previous settings.
    if (m_loaded) {
        loadAndReconcileLayout();
    }
}

int AppListModel::gridCount() const
{
    int total = 0;
    for (const auto &page : m_visiblePages) {
        total += page.size();
    }
    return total;
}

void AppListModel::parseDesktopFile(const QString &filePath,
                                    const QString &desktopId,
                                    bool isUserOverrideDir,
                                    DesktopScan &scan)
{
    QHash<QString, AppEntry> &byId = scan.byId;
    QSet<QString> &userNoDisplayIds = scan.userNoDisplayIds;

    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }

    bool inDesktopEntry = false;
    bool isApp = false;
    bool isHidden = false;
    bool isNoDisplay = false;
    bool hasOnlyShowIn = false;
    QStringList onlyShowIn;
    QStringList notShowIn;
    QString tryExec;
    AppEntry entry;
    entry.id = desktopId;
    entry.filePath = filePath;

    QString cName;
    QString cGenericName;
    QString cComment;
    QString cKeywords;
    QString locName;
    QString locGenericName;
    QString locComment;
    QString locKeywords;
    int bestNameRank = std::numeric_limits<int>::max();
    int bestGenericRank = std::numeric_limits<int>::max();
    int bestCommentRank = std::numeric_limits<int>::max();
    int bestKeywordsRank = std::numeric_limits<int>::max();

    QTextStream stream(&file);
    while (!stream.atEnd()) {
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }
        if (line.startsWith(QLatin1Char('['))) {
            inDesktopEntry = (line == QStringLiteral("[Desktop Entry]"));
            continue;
        }
        if (!inDesktopEntry) {
            continue;
        }

        const int eq = line.indexOf(QLatin1Char('='));
        if (eq <= 0) {
            continue;
        }
        const QString key = line.left(eq).trimmed();
        const QString value = line.mid(eq + 1).trimmed();

        if (key == QStringLiteral("Type")) {
            isApp = (value == QStringLiteral("Application"));
        } else if (key == QStringLiteral("Hidden")) {
            if (value.compare(QStringLiteral("true"), Qt::CaseInsensitive) == 0) {
                isHidden = true;
            }
        } else if (key == QStringLiteral("NoDisplay")) {
            if (value.compare(QStringLiteral("true"), Qt::CaseInsensitive) == 0) {
                isNoDisplay = true;
            }
        } else if (key == QStringLiteral("OnlyShowIn")) {
            hasOnlyShowIn = true;
            onlyShowIn = value.split(QLatin1Char(';'), Qt::SkipEmptyParts);
        } else if (key == QStringLiteral("NotShowIn")) {
            notShowIn = value.split(QLatin1Char(';'), Qt::SkipEmptyParts);
        } else if (key == QStringLiteral("TryExec")) {
            tryExec = value;
        } else if (key == QStringLiteral("Name")) {
            cName = value;
        } else if (key == QStringLiteral("GenericName")) {
            cGenericName = value;
        } else if (key == QStringLiteral("Comment")) {
            cComment = value;
        } else if (key == QStringLiteral("Keywords")) {
            cKeywords = value;
        } else if (key == QStringLiteral("Icon")) {
            entry.iconName = value;
        } else if (key == QStringLiteral("Exec")) {
            entry.execLine = value;
        } else if (key == QStringLiteral("Path")) {
            entry.workingDir = value;
        } else if (key == QStringLiteral("Terminal")) {
            entry.terminal = (value.compare(QStringLiteral("true"), Qt::CaseInsensitive) == 0);
        } else {
            const int lbracket = key.indexOf(QLatin1Char('['));
            if (lbracket > 0 && key.endsWith(QLatin1Char(']'))) {
                const QStringView baseKey = QStringView(key).left(lbracket);
                const QString locTag = key.mid(lbracket + 1, key.size() - lbracket - 2);
                const int rank = scan.localePrefs.indexOf(locTag);
                if (rank >= 0) {
                    if (baseKey == QLatin1String("Name") && rank < bestNameRank) {
                        bestNameRank = rank;
                        locName = value;
                    } else if (baseKey == QLatin1String("GenericName") && rank < bestGenericRank) {
                        bestGenericRank = rank;
                        locGenericName = value;
                    } else if (baseKey == QLatin1String("Comment") && rank < bestCommentRank) {
                        bestCommentRank = rank;
                        locComment = value;
                    } else if (baseKey == QLatin1String("Keywords") && rank < bestKeywordsRank) {
                        bestKeywordsRank = rank;
                        locKeywords = value;
                    }
                }
            }
        }
    }

    entry.name = !locName.isEmpty() ? locName : cName;
    entry.genericName = !locGenericName.isEmpty() ? locGenericName : cGenericName;
    entry.comment = !locComment.isEmpty() ? locComment : cComment;

    const bool hasValidAppFields = isApp && !entry.name.isEmpty() && !entry.execLine.isEmpty();

    const auto listsCurrentDesktop = [&scan](const QStringList &list) {
        return std::any_of(scan.currentDesktops.cbegin(), scan.currentDesktops.cend(), [&list](const QString &desktop) {
            return list.contains(desktop);
        });
    };
    const bool excludedHere = (hasOnlyShowIn && !listsCurrentDesktop(onlyShowIn)) || listsCurrentDesktop(notShowIn);
    // findExecutable() also checks that an absolute path exists and is executable
    const bool notInstalled = !tryExec.isEmpty() && QStandardPaths::findExecutable(tryExec).isEmpty();

    if (isHidden || excludedHere || notInstalled) {
        // Per XDG spec, Hidden=true means deleted/uninstalled; the others are not meant for this desktop/system.
        byId.remove(desktopId);
        userNoDisplayIds.remove(desktopId);
        return;
    }

    if (isNoDisplay && !(isUserOverrideDir && byId.contains(desktopId))) {
        // Native NoDisplay=true helper or user-only NoDisplay=true entry with no visible counterpart.
        byId.remove(desktopId);
        userNoDisplayIds.remove(desktopId);
        return;
    }

    if (!isNoDisplay && !hasValidAppFields) {
        return;
    }

    if (hasValidAppFields) {
        if (entry.iconName.isEmpty()) {
            entry.iconName = QStringLiteral("application-x-executable");
        }

        entry.nameFolded = foldForSearch(entry.name, scan.locale);
        entry.cNameFolded = foldForSearch(cName, scan.locale);

        QStringList searchParts;
        searchParts.reserve(9);
        const auto addPart = [&searchParts](const QString &s) {
            if (!s.isEmpty()) {
                searchParts.append(s);
            }
        };
        addPart(locName);
        addPart(locGenericName);
        addPart(locComment);
        addPart(locKeywords);
        addPart(cName);
        addPart(cGenericName);
        addPart(cComment);
        addPart(cKeywords);
        addPart(desktopId);
        entry.searchBlob = foldForSearch(searchParts.join(QLatin1Char(' ')), scan.locale);

        byId.insert(desktopId, entry);
    }

    if (isNoDisplay) {
        // User-level "Hide entry" override on an existing visible system app: keep searchable, hide from grid.
        userNoDisplayIds.insert(desktopId);
    } else {
        userNoDisplayIds.remove(desktopId);
    }
}

DesktopScan AppListModel::prepareScan()
{
    DesktopScan scan;
    resolvePlasmaLocalePrefs(scan.localePrefs, scan.locale);
    scan.currentDesktops = qEnvironmentVariable("XDG_CURRENT_DESKTOP").split(QLatin1Char(':'), Qt::SkipEmptyParts);
    if (scan.currentDesktops.isEmpty()) {
        scan.currentDesktops.append(QStringLiteral("KDE"));
    }
    return scan;
}

void AppListModel::reload()
{
    ++m_scanGeneration; // Drop any older scan still running on a worker thread
    DesktopScan scan = prepareScan();
    runScan(scan);
    applyScan(scan);
}

void AppListModel::reloadAsync()
{
    const int generation = ++m_scanGeneration;
    auto scan = std::make_shared<DesktopScan>(prepareScan());
    const QPointer<AppListModel> self(this);
    QThreadPool::globalInstance()->start([self, scan, generation]() {
        runScan(*scan);
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [self, scan, generation]() {
                if (self && self->m_scanGeneration == generation) {
                    self->applyScan(*scan);
                }
            },
            Qt::QueuedConnection);
    });
}

void AppListModel::runScan(DesktopScan &scan)
{
    // Scan system directories first, then user overrides (including Flatpak exports)
    QStringList dirs = QStandardPaths::standardLocations(QStandardPaths::ApplicationsLocation);
    const QString home = QDir::homePath();
    const QString userAppsDir = QDir::cleanPath(home + QStringLiteral("/.local/share/applications"));
    const QString flatpakSystem = QStringLiteral(PLASMAPLUS_SYSTEM_FLATPAK_APPS_DIR);
    const QString flatpakUser = QDir::cleanPath(home + QStringLiteral("/.local/share/flatpak/exports/share/applications"));
    if (!dirs.contains(flatpakSystem)) {
        dirs.append(flatpakSystem);
    }
    if (!dirs.contains(flatpakUser)) {
        dirs.prepend(flatpakUser);
    }

    // Reverse order so user-local entries override system entries with the same ID
    for (int i = dirs.size() - 1; i >= 0; --i) {
        const QString &dirPath = dirs.at(i);
        if (!QDir(dirPath).exists()) {
            continue;
        }
        const QString cleanDir = QDir::cleanPath(dirPath);
        const bool isUserOverrideDir = (cleanDir == userAppsDir || cleanDir == flatpakUser);
        QDirIterator it(dirPath, {QStringLiteral("*.desktop")}, QDir::Files | QDir::Readable, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QString filePath = it.next();
            const QString desktopId = QFileInfo(filePath).fileName();
            parseDesktopFile(filePath, desktopId, isUserOverrideDir, scan);
        }
    }
}

void AppListModel::applyScan(const DesktopScan &scan)
{
    m_localePrefs = scan.localePrefs;
    m_activeLocale = scan.locale;
    m_userNoDisplayHiddenIds = scan.userNoDisplayIds;

    m_allApps.clear();
    m_allApps.reserve(scan.byId.size());
    for (auto it = scan.byId.cbegin(); it != scan.byId.cend(); ++it) {
        m_allApps.append(it.value());
    }

    QCollator collator(m_activeLocale);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(m_allApps.begin(), m_allApps.end(), [&collator](const AppEntry &a, const AppEntry &b) {
        return collator.compare(a.name, b.name) < 0;
    });

    m_appIndexById.clear();
    m_appIdLowerToCanonical.clear();
    m_appIndexById.reserve(m_allApps.size());
    m_appIdLowerToCanonical.reserve(m_allApps.size());
    for (int i = 0; i < m_allApps.size(); ++i) {
        const QString &id = m_allApps.at(i).id;
        m_appIndexById.insert(id, i);
        m_appIdLowerToCanonical.insert(id.toLower(), id);
    }

    loadDockedAppIds();
    loadMenuHiddenAppIds();
    ensureConfigWatch();
    rebuildFiltered();
    m_loaded = true;
    loadAndReconcileLayout();
}

void AppListModel::refreshHiddenApps()
{
    if (!m_loaded) {
        return;
    }
    const QSet<QString> previousDocked = m_dockedAppIds;
    const QSet<QString> previousMenuHidden = m_menuHiddenAppIds;
    loadDockedAppIds();
    loadMenuHiddenAppIds();
    if (m_dockedAppIds != previousDocked || m_menuHiddenAppIds != previousMenuHidden) {
        loadAndReconcileLayout();
    }
}

void AppListModel::rebuildFiltered()
{
    beginResetModel();
    m_filteredIndices.clear();

    const QString needle = foldForSearch(m_filterText.trimmed(), m_activeLocale);
    if (needle.isEmpty()) {
        m_filteredIndices.reserve(m_allApps.size());
        for (int i = 0; i < m_allApps.size(); ++i) {
            m_filteredIndices.append(i);
        }
    } else {
        // Prioritize prefix matches on localized or fallback Name before general substring matches
        QVector<int> secondary;
        for (int i = 0; i < m_allApps.size(); ++i) {
            const AppEntry &app = m_allApps.at(i);
            // Pinned apps stay searchable; only entries the user hid in the menu are affected
            if (!m_searchHiddenApps && (m_menuHiddenAppIds.contains(app.id) || m_userNoDisplayHiddenIds.contains(app.id))) {
                continue;
            }
            if (app.nameFolded.startsWith(needle)
                || (!app.cNameFolded.isEmpty() && app.cNameFolded.startsWith(needle))) {
                m_filteredIndices.append(i);
            } else if (app.searchBlob.contains(needle)) {
                secondary.append(i);
            }
        }
        m_filteredIndices.append(secondary);
        if (m_searchMaxResults > 0 && m_filteredIndices.size() > m_searchMaxResults) {
            m_filteredIndices.resize(m_searchMaxResults);
        }
    }

    endResetModel();
    Q_EMIT countChanged();
}

QVariantMap AppListModel::get(int row) const
{
    if (row < 0 || row >= m_filteredIndices.size()) {
        return {};
    }
    const AppEntry &e = m_allApps.at(m_filteredIndices.at(row));
    return {
        {QStringLiteral("name"), e.name},
        {QStringLiteral("genericName"), e.genericName},
        {QStringLiteral("comment"), e.comment},
        {QStringLiteral("iconName"), e.iconName},
        {QStringLiteral("appId"), e.id},
    };
}

bool AppListModel::launchEntry(const AppEntry &entry)
{
    KShell::Errors splitErr = KShell::NoError;
    QStringList rawTokens = KShell::splitArgs(entry.execLine, KShell::NoOptions, &splitErr);
    if (splitErr != KShell::NoError || rawTokens.isEmpty()) {
        rawTokens = QProcess::splitCommand(entry.execLine);
    }
    if (rawTokens.isEmpty()) {
        return false;
    }

    QStringList expandedArgs;
    expandedArgs.reserve(rawTokens.size());

    // Expand FreeDesktop Exec field codes per token without mangling URL hex escapes (%20, %fa)
    for (const QString &token : rawTokens) {
        if (token == QLatin1String("%f") || token == QLatin1String("%F")
            || token == QLatin1String("%u") || token == QLatin1String("%U")
            || token == QLatin1String("%d") || token == QLatin1String("%D")
            || token == QLatin1String("%n") || token == QLatin1String("%N")
            || token == QLatin1String("%v") || token == QLatin1String("%m")) {
            continue;
        }
        if (token == QLatin1String("%i")) {
            if (!entry.iconName.isEmpty()) {
                expandedArgs.append(QStringLiteral("--icon"));
                expandedArgs.append(entry.iconName);
            }
            continue;
        }

        QString out;
        out.reserve(token.size());
        for (int i = 0; i < token.size(); ++i) {
            const QChar ch = token.at(i);
            if (ch == QLatin1Char('%') && i + 1 < token.size()) {
                const QChar next = token.at(i + 1);
                const char16_t u = next.unicode();
                if (u == u'%') {
                    out.append(QLatin1Char('%'));
                    ++i;
                } else if (u == u'c') {
                    out.append(entry.name);
                    ++i;
                } else if (u == u'k') {
                    out.append(entry.filePath);
                    ++i;
                } else if (u == u'f' || u == u'F' || u == u'u' || u == u'U'
                           || u == u'd' || u == u'D' || u == u'n' || u == u'N'
                           || u == u'i' || u == u'v' || u == u'm') {
                    ++i;
                } else {
                    out.append(ch);
                    out.append(next);
                    ++i;
                }
            } else {
                out.append(ch);
            }
        }
        expandedArgs.append(out);
    }

    if (expandedArgs.isEmpty()) {
        return false;
    }

    const QString workDir = (!entry.workingDir.isEmpty() && QDir(entry.workingDir).exists())
        ? entry.workingDir
        : QString();

    if (entry.terminal) {
        const KConfigGroup generalGroup = KSharedConfig::openConfig(QStringLiteral("kdeglobals"))->group(QStringLiteral("General"));
        const QString termApp = generalGroup.readEntry(QStringLiteral("TerminalApplication"), QStringLiteral("konsole"));
        QStringList termArgs = {QStringLiteral("-e")};
        termArgs.append(expandedArgs);
        qint64 termPid = 0;
        const bool termStarted = QProcess::startDetached(termApp, termArgs, workDir, &termPid);
        if (termStarted) {
            moveToAppScope(termPid, entry.id);
        }
        return termStarted;
    }

    const QString program = expandedArgs.takeFirst();
    qint64 pid = 0;
    const bool started = QProcess::startDetached(program, expandedArgs, workDir, &pid);
    if (started) {
        moveToAppScope(pid, entry.id);
    }
    return started;
}

bool AppListModel::launchAt(int row)
{
    if (row < 0 || row >= m_filteredIndices.size()) {
        return false;
    }
    return launchEntry(m_allApps.at(m_filteredIndices.at(row)));
}

QString AppListModel::layoutFilePath() const
{
    return QDir::homePath() + QLatin1String(PlasmaPlusBrand::kLayoutRelPath);
}

QString AppListModel::matchCanonicalAppId(const QString &candidate) const
{
    QString c = candidate.trimmed();
    if (c.isEmpty()) {
        return {};
    }
    if (c.startsWith(QLatin1Char('!'))) {
        c = c.mid(1).trimmed();
    }
    if (c.endsWith(QLatin1Char(';'))) {
        c.chop(1);
    }
    if (m_appIndexById.contains(c)) {
        return c;
    }
    const QString lower = c.toLower();
    if (m_appIdLowerToCanonical.contains(lower)) {
        return m_appIdLowerToCanonical.value(lower);
    }
    if (!lower.endsWith(QStringLiteral(".desktop"))) {
        const QString withDesktop = lower + QStringLiteral(".desktop");
        if (m_appIdLowerToCanonical.contains(withDesktop)) {
            return m_appIdLowerToCanonical.value(withDesktop);
        }
        const QString withKde = QStringLiteral("org.kde.") + withDesktop;
        if (m_appIdLowerToCanonical.contains(withKde)) {
            return m_appIdLowerToCanonical.value(withKde);
        }
    }
    return {};
}

static QString readMimeDefaultDesktopId(const QString &mimeType)
{
    const QString mimeAppsPath = QDir::homePath() + QStringLiteral("/.config/mimeapps.list");
    QFile file(mimeAppsPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    bool inDefaults = false;
    QTextStream stream(&file);
    while (!stream.atEnd()) {
        const QString line = stream.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }
        if (line.startsWith(QLatin1Char('['))) {
            inDefaults = (line == QStringLiteral("[Default Applications]"));
            continue;
        }
        if (!inDefaults) {
            continue;
        }
        const int eq = line.indexOf(QLatin1Char('='));
        if (eq > 0 && line.left(eq).trimmed() == mimeType) {
            const QStringList entries = line.mid(eq + 1).trimmed().split(QLatin1Char(';'), Qt::SkipEmptyParts);
            if (!entries.isEmpty()) {
                return entries.first().trimmed();
            }
        }
    }
    return {};
}

void AppListModel::loadDockedAppIds()
{
    m_dockedAppIds.clear();
    if (!m_hideDockedApps) {
        return;
    }

    const QString appletsPath = appletsConfigPath();
    QFile file(appletsPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }

    auto kdeGlobals = KSharedConfig::openConfig(QStringLiteral("kdeglobals"));
    kdeGlobals->reparseConfiguration();
    const KConfigGroup generalGroup = kdeGlobals->group(QStringLiteral("General"));

    QTextStream stream(&file);
    while (!stream.atEnd()) {
        const QString line = stream.readLine().trimmed();
        if (!line.startsWith(QStringLiteral("launchers="))) {
            continue;
        }
        const QStringList tokens = line.mid(10).split(QLatin1Char(','), Qt::SkipEmptyParts);
        for (const QString &rawToken : tokens) {
            const QString token = rawToken.trimmed();
            QString resolved;

            if (token.startsWith(QStringLiteral("applications:"))) {
                resolved = matchCanonicalAppId(token.mid(13));
            } else if (token.startsWith(QStringLiteral("file://"))) {
                const QString localPath = QUrl(token).toLocalFile();
                resolved = matchCanonicalAppId(QFileInfo(localPath).fileName());
            } else if (token.startsWith(QStringLiteral("preferred://"))) {
                const QString kind = token.mid(12).toLower();
                if (kind == QStringLiteral("browser")) {
                    resolved = matchCanonicalAppId(generalGroup.readEntry(QStringLiteral("BrowserApplication"), QString()));
                    if (resolved.isEmpty()) {
                        resolved = matchCanonicalAppId(readMimeDefaultDesktopId(QStringLiteral("x-scheme-handler/https")));
                    }
                    if (resolved.isEmpty()) {
                        resolved = matchCanonicalAppId(readMimeDefaultDesktopId(QStringLiteral("x-scheme-handler/http")));
                    }
                } else if (kind == QStringLiteral("terminal")) {
                    resolved = matchCanonicalAppId(generalGroup.readEntry(QStringLiteral("TerminalApplication"), QStringLiteral("konsole")));
                    if (resolved.isEmpty()) {
                        resolved = matchCanonicalAppId(QStringLiteral("org.kde.konsole.desktop"));
                    }
                } else if (kind == QStringLiteral("filemanager")) {
                    resolved = matchCanonicalAppId(readMimeDefaultDesktopId(QStringLiteral("inode/directory")));
                    if (resolved.isEmpty()) {
                        resolved = matchCanonicalAppId(generalGroup.readEntry(QStringLiteral("FileManager"), QString()));
                    }
                    if (resolved.isEmpty()) {
                        const QStringList fallbacks = {
                            QStringLiteral("org.kde.dolphin.desktop"),
                            QStringLiteral("dolphin.desktop"),
                            QStringLiteral("thunar.desktop"),
                            QStringLiteral("nautilus.desktop"),
                            QStringLiteral("nemo.desktop"),
                            QStringLiteral("pcmanfm-qt.desktop"),
                        };
                        for (const QString &fb : fallbacks) {
                            resolved = matchCanonicalAppId(fb);
                            if (!resolved.isEmpty()) {
                                break;
                            }
                        }
                    }
                } else if (kind == QStringLiteral("mailer")) {
                    resolved = matchCanonicalAppId(generalGroup.readEntry(QStringLiteral("EmailClient"), QString()));
                    if (resolved.isEmpty()) {
                        resolved = matchCanonicalAppId(readMimeDefaultDesktopId(QStringLiteral("x-scheme-handler/mailto")));
                    }
                }
            } else if (token.endsWith(QStringLiteral(".desktop"), Qt::CaseInsensitive)) {
                resolved = matchCanonicalAppId(QFileInfo(token).fileName());
            }

            if (!resolved.isEmpty()) {
                m_dockedAppIds.insert(resolved);
            }
        }
    }
}

void AppListModel::loadMenuHiddenAppIds()
{
    m_menuHiddenAppIds.clear();

    QFile file(kmenueditMenuPath());
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return;
    }

    QXmlStreamReader xml(&file);
    QVector<QString> menuStack;
    bool inInclude = false;
    bool inExclude = false;

    while (!xml.atEnd()) {
        const QXmlStreamReader::TokenType token = xml.readNext();
        if (token == QXmlStreamReader::StartElement) {
            const QStringView tag = xml.name();
            if (tag == QLatin1String("Menu")) {
                menuStack.append(QString());
                inInclude = false;
                inExclude = false;
            } else if (tag == QLatin1String("Name") && !menuStack.isEmpty() && !inInclude && !inExclude) {
                menuStack.last() = xml.readElementText().trimmed();
            } else if (!menuStack.isEmpty() && menuStack.last() == QLatin1String(".hidden")) {
                if (tag == QLatin1String("Include")) {
                    inInclude = true;
                } else if (tag == QLatin1String("Exclude")) {
                    inExclude = true;
                } else if (tag == QLatin1String("Filename") && (inInclude || inExclude)) {
                    const QString rawFilename = xml.readElementText().trimmed();
                    if (!rawFilename.isEmpty()) {
                        const QString canonical = matchCanonicalAppId(rawFilename);
                        if (inInclude) {
                            m_menuHiddenAppIds.insert(!canonical.isEmpty() ? canonical : rawFilename);
                        } else {
                            if (!canonical.isEmpty()) {
                                m_menuHiddenAppIds.remove(canonical);
                            }
                            m_menuHiddenAppIds.remove(rawFilename);
                        }
                    }
                }
            }
        } else if (token == QXmlStreamReader::EndElement) {
            const QStringView tag = xml.name();
            if (tag == QLatin1String("Include")) {
                inInclude = false;
            } else if (tag == QLatin1String("Exclude")) {
                inExclude = false;
            } else if (tag == QLatin1String("Menu")) {
                if (!menuStack.isEmpty()) {
                    menuStack.removeLast();
                }
                inInclude = false;
                inExclude = false;
            }
        }
    }
}

bool AppListModel::isAppHiddenFromGrid(const QString &appId) const
{
    return (m_hideDockedApps && m_dockedAppIds.contains(appId))
        || m_menuHiddenAppIds.contains(appId)
        || m_userNoDisplayHiddenIds.contains(appId);
}

bool AppListModel::isGridItemVisible(const GridItem &item) const
{
    if (isEmptyGridItem(item)) {
        return false;
    }
    if (!item.isFolder) {
        return !isAppHiddenFromGrid(item.id) && m_appIndexById.contains(item.id);
    }
    const auto it = m_folders.constFind(item.id);
    if (it == m_folders.cend()) {
        return false;
    }
    for (const QString &appId : it->appIds) {
        if (!isAppHiddenFromGrid(appId) && m_appIndexById.contains(appId)) {
            return true;
        }
    }
    return false;
}

int AppListModel::visibleItemCountInRawPage(const QVector<GridItem> &rawPage) const
{
    int vis = 0;
    for (const GridItem &item : rawPage) {
        if (isGridItemVisible(item)) {
            ++vis;
        }
    }
    return vis;
}

void AppListModel::normalizeAllPages()
{
    // Spill excess visible items onto subsequent pages when gridCols * gridRows shrinks
    for (int p = 0; p < m_allPages.size(); ++p) {
        while (visibleItemCountInRawPage(m_allPages.at(p)) > m_maxItemsPerPage) {
            // Find the last visible item on page p to spill forward cleanly
            int spillIdx = -1;
            for (int i = m_allPages.at(p).size() - 1; i >= 0; --i) {
                if (isGridItemVisible(m_allPages.at(p).at(i))) {
                    spillIdx = i;
                    break;
                }
            }
            if (spillIdx < 0) {
                break;
            }
            if (p + 1 >= m_allPages.size()) {
                m_allPages.append(QVector<GridItem>{});
            }
            if (m_freePlacement) {
                const GridItem spilled = m_allPages.at(p).at(spillIdx);
                m_allPages[p][spillIdx] = GridItem{false, QString(), true};

                QVector<GridItem> &nextPage = m_allPages[p + 1];
                bool placed = false;
                const int scanLimit = qMin(nextPage.size(), m_maxItemsPerPage);
                for (int s = 0; s < scanLimit; ++s) {
                    if (isEmptyGridItem(nextPage.at(s))) {
                        nextPage[s] = spilled;
                        placed = true;
                        break;
                    }
                }
                if (!placed) {
                    if (nextPage.size() < m_maxItemsPerPage) {
                        nextPage.append(spilled);
                    } else {
                        nextPage.prepend(spilled);
                    }
                }
            } else {
                const GridItem spilled = m_allPages[p].takeAt(spillIdx);
                m_allPages[p + 1].prepend(spilled);
            }
        }
    }
}

bool AppListModel::findAllPosForVisiblePos(int visPage, int visSlot, int *outAllPage, int *outAllSlot) const
{
    if (visPage < 0 || visPage >= m_visiblePages.size()
        || visSlot < 0 || visSlot >= m_visiblePages.at(visPage).size()) {
        return false;
    }
    const GridItem &target = m_visiblePages.at(visPage).at(visSlot);
    if (isEmptyGridItem(target)) {
        return false;
    }
    for (int p = 0; p < m_allPages.size(); ++p) {
        for (int s = 0; s < m_allPages.at(p).size(); ++s) {
            const GridItem &cur = m_allPages.at(p).at(s);
            if (!isEmptyGridItem(cur) && cur.isFolder == target.isFolder && cur.id == target.id) {
                if (outAllPage) {
                    *outAllPage = p;
                }
                if (outAllSlot) {
                    *outAllSlot = s;
                }
                return true;
            }
        }
    }
    return false;
}

bool AppListModel::findVisiblePosForItem(const GridItem &item, int *outVisPage, int *outVisSlot) const
{
    if (isEmptyGridItem(item)) {
        return false;
    }
    for (int p = 0; p < m_visiblePages.size(); ++p) {
        for (int s = 0; s < m_visiblePages.at(p).size(); ++s) {
            const GridItem &cur = m_visiblePages.at(p).at(s);
            if (!isEmptyGridItem(cur) && cur.isFolder == item.isFolder && cur.id == item.id) {
                if (outVisPage) {
                    *outVisPage = p;
                }
                if (outVisSlot) {
                    *outVisSlot = s;
                }
                return true;
            }
        }
    }
    return false;
}

void AppListModel::rebuildVisibleGrid()
{
    m_visiblePages.clear();
    m_visiblePageToRawPage.clear();
    m_visiblePages.reserve(m_allPages.size());
    m_visiblePageToRawPage.reserve(m_allPages.size());

    for (int rawIdx = 0; rawIdx < m_allPages.size(); ++rawIdx) {
        const QVector<GridItem> &rawPage = m_allPages.at(rawIdx);

        if (m_freePlacement) {
            if (visibleItemCountInRawPage(rawPage) <= 0) {
                continue;
            }

            if (!m_foldersDisabled) {
                QVector<GridItem> visPage(m_maxItemsPerPage, GridItem{false, QString(), true});
                QVector<GridItem> overflow;
                for (int s = 0; s < rawPage.size(); ++s) {
                    const GridItem &item = rawPage.at(s);
                    if (!isGridItemVisible(item)) {
                        continue;
                    }
                    if (s < m_maxItemsPerPage) {
                        visPage[s] = item;
                    } else {
                        overflow.append(item);
                    }
                }

                int overflowIdx = 0;
                for (int s = 0; s < m_maxItemsPerPage && overflowIdx < overflow.size(); ++s) {
                    if (isEmptyGridItem(visPage.at(s))) {
                        visPage[s] = overflow.at(overflowIdx++);
                    }
                }
                m_visiblePages.append(visPage);
                m_visiblePageToRawPage.append(rawIdx);

                while (overflowIdx < overflow.size()) {
                    QVector<GridItem> extraPage(m_maxItemsPerPage, GridItem{false, QString(), true});
                    for (int s = 0; s < m_maxItemsPerPage && overflowIdx < overflow.size(); ++s) {
                        extraPage[s] = overflow.at(overflowIdx++);
                    }
                    m_visiblePages.append(extraPage);
                    m_visiblePageToRawPage.append(rawIdx);
                }
            } else {
                // Non-destructively flatten folder members inline while keeping free slots intact
                QVector<GridItem> visPage(m_maxItemsPerPage, GridItem{false, QString(), true});
                QVector<GridItem> overflow;
                int cursor = 0;
                for (int s = 0; s < rawPage.size(); ++s) {
                    const GridItem &item = rawPage.at(s);
                    if (!isGridItemVisible(item)) {
                        continue;
                    }
                    if (!item.isFolder) {
                        const int targetSlot = qMax(s, cursor);
                        if (targetSlot < m_maxItemsPerPage) {
                            visPage[targetSlot] = item;
                        } else {
                            overflow.append(item);
                        }
                        cursor = targetSlot + 1;
                    } else {
                        const auto it = m_folders.constFind(item.id);
                        if (it == m_folders.cend()) {
                            continue;
                        }
                        bool placedFirst = false;
                        for (const QString &appId : it->appIds) {
                            if (isAppHiddenFromGrid(appId) || !m_appIndexById.contains(appId)) {
                                continue;
                            }
                            const int targetSlot = placedFirst ? cursor : qMax(s, cursor);
                            placedFirst = true;
                            const GridItem flatApp{false, appId, false};
                            if (targetSlot < m_maxItemsPerPage) {
                                visPage[targetSlot] = flatApp;
                            } else {
                                overflow.append(flatApp);
                            }
                            cursor = targetSlot + 1;
                        }
                    }
                }
                m_visiblePages.append(visPage);
                m_visiblePageToRawPage.append(rawIdx);

                int overflowIdx = 0;
                while (overflowIdx < overflow.size()) {
                    QVector<GridItem> extraPage(m_maxItemsPerPage, GridItem{false, QString(), true});
                    for (int s = 0; s < m_maxItemsPerPage && overflowIdx < overflow.size(); ++s) {
                        extraPage[s] = overflow.at(overflowIdx++);
                    }
                    m_visiblePages.append(extraPage);
                    m_visiblePageToRawPage.append(rawIdx);
                }
            }
        } else {
            QVector<GridItem> visPage;
            visPage.reserve(rawPage.size());
            for (const GridItem &item : rawPage) {
                if (isEmptyGridItem(item)) {
                    continue;
                }
                if (!item.isFolder) {
                    if (!isAppHiddenFromGrid(item.id) && m_appIndexById.contains(item.id)) {
                        visPage.append(item);
                    }
                } else {
                    const auto it = m_folders.constFind(item.id);
                    if (it == m_folders.cend()) {
                        continue;
                    }
                    if (m_foldersDisabled) {
                        for (const QString &appId : it->appIds) {
                            if (!isAppHiddenFromGrid(appId) && m_appIndexById.contains(appId)) {
                                visPage.append(GridItem{false, appId, false});
                            }
                        }
                    } else if (isGridItemVisible(item)) {
                        visPage.append(item);
                    }
                }
            }
            if (!visPage.isEmpty()) {
                for (int offset = 0; offset < visPage.size(); offset += m_maxItemsPerPage) {
                    m_visiblePages.append(visPage.mid(offset, m_maxItemsPerPage));
                    m_visiblePageToRawPage.append(rawIdx);
                }
            }
        }
    }

    if (m_visiblePages.isEmpty()) {
        if (m_freePlacement) {
            m_visiblePages.append(QVector<GridItem>(m_maxItemsPerPage, GridItem{false, QString(), true}));
        } else {
            m_visiblePages.append(QVector<GridItem>{});
        }
        m_visiblePageToRawPage.append(m_allPages.isEmpty() ? -1 : 0);
    }
}

QString AppListModel::generateFolderId() const
{
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    QString candidate = QStringLiteral("folder_") + QString::number(nowMs);
    int suffix = 1;
    while (m_folders.contains(candidate)) {
        candidate = QStringLiteral("folder_") + QString::number(nowMs) + QLatin1Char('_') + QString::number(suffix++);
    }
    return candidate;
}

void AppListModel::notifyGridChanged()
{
    ++m_layoutRevision;
    Q_EMIT gridLayoutChanged();
}

void AppListModel::loadAndReconcileLayout()
{
    m_allPages.clear();
    m_folders.clear();

    QSet<QString> placedAppIds;
    QSet<QString> usedFolderIds;

    const auto appendEmptySlot = [](QVector<GridItem> &page) {
        page.append(GridItem{false, QString(), true});
    };

    auto parseItemIntoPage = [&](const QJsonObject &obj, QVector<GridItem> &targetPage) {
        const QString type = obj.value(QStringLiteral("type")).toString();
        if (type == QStringLiteral("empty")) {
            appendEmptySlot(targetPage);
        } else if (type == QStringLiteral("app")) {
            const QString appId = obj.value(QStringLiteral("id")).toString();
            if (!appId.isEmpty() && m_appIndexById.contains(appId) && !placedAppIds.contains(appId)) {
                placedAppIds.insert(appId);
                targetPage.append(GridItem{false, appId, false});
            } else if (m_freePlacement) {
                // Keep the slot of an uninstalled app free so its neighbours stay where they were
                appendEmptySlot(targetPage);
            }
        } else if (type == QStringLiteral("folder")) {
            QString folderId = obj.value(QStringLiteral("id")).toString().trimmed();
            if (folderId.isEmpty() || usedFolderIds.contains(folderId)) {
                folderId = generateFolderId();
            }
            QString folderName = obj.value(QStringLiteral("name")).toString().trimmed();
            if (folderName.isEmpty()) {
                folderName = QStringLiteral("Folder");
            }

            QStringList validApps;
            const QJsonArray appsArray = obj.value(QStringLiteral("apps")).toArray();
            for (const QJsonValue &appVal : appsArray) {
                const QString appId = appVal.toString();
                if (!appId.isEmpty() && m_appIndexById.contains(appId) && !placedAppIds.contains(appId)) {
                    placedAppIds.insert(appId);
                    validApps.append(appId);
                }
            }

            if (!validApps.isEmpty()) {
                usedFolderIds.insert(folderId);
                m_folders.insert(folderId, FolderEntry{folderId, folderName, validApps});
                targetPage.append(GridItem{true, folderId, false});
            } else if (m_freePlacement) {
                appendEmptySlot(targetPage);
            }
        }
    };

    QFile file(layoutFilePath());
    if (file.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
        if (!doc.object().value(QStringLiteral("pages")).isArray()
            && !doc.object().value(QStringLiteral("items")).isArray()) {
            // The next save replaces this file, so keep a copy of whatever the user had.
            const QString backupPath = layoutFilePath() + QStringLiteral(".bak");
            QFile::remove(backupPath);
            QFile::copy(layoutFilePath(), backupPath);
            qWarning("Plasma Plus: unreadable App Grid layout, copied to %s", qPrintable(backupPath));
        }
        if (doc.isObject()) {
            const QJsonObject rootObj = doc.object();
            if (rootObj.contains(QStringLiteral("pages")) && rootObj.value(QStringLiteral("pages")).isArray()) {
                const QJsonArray pagesArray = rootObj.value(QStringLiteral("pages")).toArray();
                for (const QJsonValue &pageVal : pagesArray) {
                    if (!pageVal.isArray()) {
                        continue;
                    }
                    QVector<GridItem> page;
                    const QJsonArray pageItems = pageVal.toArray();
                    for (const QJsonValue &itemVal : pageItems) {
                        if (itemVal.isObject()) {
                            parseItemIntoPage(itemVal.toObject(), page);
                        }
                    }
                    bool hasNonEmpty = false;
                    for (const GridItem &item : page) {
                        if (!isEmptyGridItem(item)) {
                            hasNonEmpty = true;
                            break;
                        }
                    }
                    if (hasNonEmpty) {
                        m_allPages.append(page);
                    }
                }
            } else if (rootObj.contains(QStringLiteral("items")) && rootObj.value(QStringLiteral("items")).isArray()) {
                // Migrate legacy flat "items" layout into explicit pages
                QVector<GridItem> flat;
                const QJsonArray items = rootObj.value(QStringLiteral("items")).toArray();
                for (const QJsonValue &val : items) {
                    if (val.isObject()) {
                        parseItemIntoPage(val.toObject(), flat);
                    }
                }
                for (int offset = 0; offset < flat.size(); offset += m_maxItemsPerPage) {
                    m_allPages.append(flat.mid(offset, m_maxItemsPerPage));
                }
            }
        }
    }

    if (m_allPages.isEmpty()) {
        m_allPages.append(QVector<GridItem>{});
    }

    for (const AppEntry &app : m_allApps) {
        if (placedAppIds.contains(app.id)) {
            continue;
        }
        placedAppIds.insert(app.id);
        if (!isAppHiddenFromGrid(app.id) && visibleItemCountInRawPage(m_allPages.last()) >= m_maxItemsPerPage) {
            m_allPages.append(QVector<GridItem>{});
        }
        if (m_freePlacement && !isAppHiddenFromGrid(app.id) && m_allPages.last().size() >= m_maxItemsPerPage) {
            bool placedInEmpty = false;
            for (int s = 0; s < m_maxItemsPerPage && s < m_allPages.last().size(); ++s) {
                if (isEmptyGridItem(m_allPages.last().at(s))) {
                    m_allPages.last()[s] = GridItem{false, app.id, false};
                    placedInEmpty = true;
                    break;
                }
            }
            if (!placedInEmpty) {
                m_allPages.last().append(GridItem{false, app.id, false});
            }
        } else {
            m_allPages.last().append(GridItem{false, app.id, false});
        }
    }

    normalizeAllPages();
    rebuildVisibleGrid();
    notifyGridChanged();
}

void AppListModel::saveLayout() const
{
    const QString path = layoutFilePath();
    std::error_code ec;
    std::filesystem::create_directories(
        std::filesystem::path(QFileInfo(path).absolutePath().toUtf8().constData()), ec);

    QJsonArray pagesArray;
    for (const QVector<GridItem> &page : m_allPages) {
        int lastNonEmpty = -1;
        for (int i = page.size() - 1; i >= 0; --i) {
            if (!isEmptyGridItem(page.at(i))) {
                lastNonEmpty = i;
                break;
            }
        }
        if (lastNonEmpty < 0) {
            continue;
        }
        QJsonArray pageItems;
        for (int i = 0; i <= lastNonEmpty; ++i) {
            const GridItem &item = page.at(i);
            if (isEmptyGridItem(item)) {
                QJsonObject obj;
                obj.insert(QStringLiteral("type"), QStringLiteral("empty"));
                pageItems.append(obj);
            } else if (!item.isFolder) {
                QJsonObject obj;
                obj.insert(QStringLiteral("type"), QStringLiteral("app"));
                obj.insert(QStringLiteral("id"), item.id);
                pageItems.append(obj);
            } else {
                const auto it = m_folders.constFind(item.id);
                if (it == m_folders.cend()) {
                    QJsonObject obj;
                    obj.insert(QStringLiteral("type"), QStringLiteral("empty"));
                    pageItems.append(obj);
                    continue;
                }
                QJsonObject obj;
                obj.insert(QStringLiteral("type"), QStringLiteral("folder"));
                obj.insert(QStringLiteral("id"), it->id);
                obj.insert(QStringLiteral("name"), it->name);
                obj.insert(QStringLiteral("apps"), QJsonArray::fromStringList(it->appIds));
                pageItems.append(obj);
            }
        }
        if (!pageItems.isEmpty()) {
            pagesArray.append(pageItems);
        }
    }

    QJsonObject root;
    root.insert(QStringLiteral("pages"), pagesArray);

    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
        file.commit();
    }
}

QVariantMap AppListModel::buildItemMap(const GridItem &item) const
{
    if (isEmptyGridItem(item)) {
        return {
            {QStringLiteral("isEmpty"), true},
            {QStringLiteral("isFolder"), false},
        };
    }

    if (!item.isFolder) {
        const int appIdx = m_appIndexById.value(item.id, -1);
        if (appIdx < 0) {
            return {};
        }
        const AppEntry &e = m_allApps.at(appIdx);
        return {
            {QStringLiteral("isEmpty"), false},
            {QStringLiteral("isFolder"), false},
            {QStringLiteral("id"), e.id},
            {QStringLiteral("name"), e.name},
            {QStringLiteral("iconName"), e.iconName},
            {QStringLiteral("comment"), e.comment},
        };
    }

    const auto it = m_folders.constFind(item.id);
    if (it == m_folders.cend()) {
        return {};
    }

    QStringList previewIcons;
    int validCount = 0;
    for (const QString &appId : it->appIds) {
        if (isAppHiddenFromGrid(appId)) {
            continue;
        }
        const int appIdx = m_appIndexById.value(appId, -1);
        if (appIdx < 0) {
            continue;
        }
        ++validCount;
        if (previewIcons.size() < 4) {
            previewIcons.append(m_allApps.at(appIdx).iconName);
        }
    }

    return {
        {QStringLiteral("isEmpty"), false},
        {QStringLiteral("isFolder"), true},
        {QStringLiteral("id"), it->id},
        {QStringLiteral("name"), it->name},
        {QStringLiteral("appCount"), validCount},
        {QStringLiteral("previewIcons"), previewIcons},
    };
}

int AppListModel::pageItemCount(int pageIndex) const
{
    if (pageIndex < 0 || pageIndex >= m_visiblePages.size()) {
        return 0;
    }
    return m_visiblePages.at(pageIndex).size();
}

QVariantMap AppListModel::getPageItem(int pageIndex, int slotIndex) const
{
    if (pageIndex < 0 || pageIndex >= m_visiblePages.size()) {
        return {};
    }
    if (slotIndex < 0 || slotIndex >= m_maxItemsPerPage) {
        return {};
    }
    const QVector<GridItem> &page = m_visiblePages.at(pageIndex);
    if (slotIndex >= page.size()) {
        return {
            {QStringLiteral("isEmpty"), true},
            {QStringLiteral("isFolder"), false},
        };
    }
    return buildItemMap(page.at(slotIndex));
}

QVariantMap AppListModel::getGridItem(int index) const
{
    if (index < 0) {
        return {};
    }
    int remaining = index;
    for (const auto &page : m_visiblePages) {
        if (remaining < page.size()) {
            return buildItemMap(page.at(remaining));
        }
        remaining -= page.size();
    }
    return {};
}

QVariantList AppListModel::getFolderApps(const QString &folderId) const
{
    const auto it = m_folders.constFind(folderId);
    if (it == m_folders.cend()) {
        return {};
    }

    QVariantList result;
    for (const QString &appId : it->appIds) {
        if (isAppHiddenFromGrid(appId)) {
            continue;
        }
        const int appIdx = m_appIndexById.value(appId, -1);
        if (appIdx < 0) {
            continue;
        }
        const AppEntry &e = m_allApps.at(appIdx);
        result.append(QVariantMap{
            {QStringLiteral("id"), e.id},
            {QStringLiteral("name"), e.name},
            {QStringLiteral("iconName"), e.iconName},
            {QStringLiteral("indexInFolder"), result.size()},
        });
    }
    return result;
}

bool AppListModel::launchGridApp(int gridIndex)
{
    if (gridIndex < 0) {
        return false;
    }
    int remaining = gridIndex;
    for (const auto &page : m_visiblePages) {
        if (remaining < page.size()) {
            const GridItem &item = page.at(remaining);
            if (isEmptyGridItem(item) || item.isFolder) {
                return false;
            }
            return launchAppById(item.id);
        }
        remaining -= page.size();
    }
    return false;
}

bool AppListModel::launchAppById(const QString &appId)
{
    const int appIdx = m_appIndexById.value(appId, -1);
    if (appIdx < 0) {
        return false;
    }
    return launchEntry(m_allApps.at(appIdx));
}

QVariantMap AppListModel::movePageItem(int fromPage, int fromSlot, int toPage, int toSlot)
{
    int allFromPage = -1;
    int allFromSlot = -1;
    if (!findAllPosForVisiblePos(fromPage, fromSlot, &allFromPage, &allFromSlot)) {
        return {};
    }

    const GridItem movedItem = m_allPages.at(allFromPage).at(allFromSlot);

    if (m_freePlacement && !m_foldersDisabled) {
        const int clampedToSlot = qBound(0, toSlot, m_maxItemsPerPage - 1);
        if (toPage >= m_visiblePages.size()) {
            QVector<GridItem> newPage(clampedToSlot + 1, GridItem{false, QString(), true});
            newPage[clampedToSlot] = movedItem;
            m_allPages.append(newPage);
            m_allPages[allFromPage][allFromSlot] = GridItem{false, QString(), true};
        } else if (toPage >= 0) {
            const int allToPage = (toPage < m_visiblePageToRawPage.size()) ? m_visiblePageToRawPage.at(toPage) : -1;
            if (allToPage < 0 || allToPage >= m_allPages.size()) {
                return {};
            }
            while (m_allPages[allToPage].size() <= clampedToSlot) {
                m_allPages[allToPage].append(GridItem{false, QString(), true});
            }
            if (allToPage == allFromPage && clampedToSlot == allFromSlot) {
                return {
                    {QStringLiteral("page"), fromPage},
                    {QStringLiteral("slot"), fromSlot},
                };
            }
            const GridItem targetItem = m_allPages.at(allToPage).at(clampedToSlot);
            if (isEmptyGridItem(targetItem) || !isGridItemVisible(targetItem)) {
                if (!isEmptyGridItem(targetItem)) {
                    // Relocate hidden item to page tail so it is never lost
                    m_allPages[allToPage].append(targetItem);
                }
                m_allPages[allToPage][clampedToSlot] = movedItem;
                m_allPages[allFromPage][allFromSlot] = GridItem{false, QString(), true};
            } else {
                m_allPages[allToPage][clampedToSlot] = movedItem;
                m_allPages[allFromPage][allFromSlot] = targetItem;
            }
        } else {
            return {};
        }

        compactEmptyPages();
    } else {
        if (toPage == fromPage) {
            const int maxSlot = m_visiblePages.at(fromPage).size() - 1;
            const int clampedToSlot = qBound(0, toSlot, maxSlot);
            if (clampedToSlot == fromSlot) {
                return {
                    {QStringLiteral("page"), fromPage},
                    {QStringLiteral("slot"), fromSlot},
                };
            }
            int allToPage = -1;
            int allToSlot = -1;
            if (!findAllPosForVisiblePos(toPage, clampedToSlot, &allToPage, &allToSlot)) {
                int nearest = -1;
                for (int s = clampedToSlot; s >= 0; --s) {
                    if (findAllPosForVisiblePos(toPage, s, &allToPage, &allToSlot)) {
                        nearest = s;
                        break;
                    }
                }
                if (nearest < 0) {
                    for (int s = clampedToSlot + 1; s < m_visiblePages.at(toPage).size(); ++s) {
                        if (findAllPosForVisiblePos(toPage, s, &allToPage, &allToSlot)) {
                            nearest = s;
                            break;
                        }
                    }
                }
                if (nearest < 0) {
                    return {};
                }
            }
            if (allFromPage == allToPage) {
                m_allPages[allFromPage].move(allFromSlot, allToSlot);
            } else {
                m_allPages[allFromPage].removeAt(allFromSlot);
                m_allPages[allToPage].insert(qBound(0, allToSlot, m_allPages.at(allToPage).size()), movedItem);
            }
        } else if (toPage >= m_visiblePages.size()) {
            // Dragged onto the trailing new drop page: append a fresh page
            m_allPages[allFromPage].removeAt(allFromSlot);
            m_allPages.append(QVector<GridItem>{movedItem});
        } else if (toPage >= 0) {
            const int visCountOnTarget = m_visiblePages.at(toPage).size();
            const int clampedToSlot = qBound(0, toSlot, visCountOnTarget);

            int allTargetPage = -1;
            int allInsertSlot = 0;
            bool foundTarget = false;
            if (clampedToSlot < visCountOnTarget) {
                foundTarget = findAllPosForVisiblePos(toPage, clampedToSlot, &allTargetPage, &allInsertSlot);
            }
            if (!foundTarget) {
                for (int s = qMin(clampedToSlot, visCountOnTarget - 1); s >= 0; --s) {
                    if (findAllPosForVisiblePos(toPage, s, &allTargetPage, &allInsertSlot)) {
                        if (s < clampedToSlot) {
                            ++allInsertSlot;
                        }
                        foundTarget = true;
                        break;
                    }
                }
            }
            if (!foundTarget) {
                for (int s = clampedToSlot + 1; s < visCountOnTarget; ++s) {
                    if (findAllPosForVisiblePos(toPage, s, &allTargetPage, &allInsertSlot)) {
                        foundTarget = true;
                        break;
                    }
                }
            }
            if (!foundTarget) {
                return {};
            }

            m_allPages[allFromPage].removeAt(allFromSlot);
            m_allPages[allTargetPage].insert(qBound(0, allInsertSlot, m_allPages.at(allTargetPage).size()), movedItem);
            normalizeAllPages();
        } else {
            return {};
        }

        rebuildVisibleGrid();
        saveLayout();
        notifyGridChanged();
    }

    int newVisPage = fromPage;
    int newVisSlot = fromSlot;
    findVisiblePosForItem(movedItem, &newVisPage, &newVisSlot);
    return {
        {QStringLiteral("page"), newVisPage},
        {QStringLiteral("slot"), newVisSlot},
    };
}

QString AppListModel::dropOntoPageItem(int srcPage, int srcSlot, int dstPage, int dstSlot)
{
    if (m_foldersDisabled) {
        return {};
    }

    int allSrcPage = -1;
    int allSrcSlot = -1;
    int allDstPage = -1;
    int allDstSlot = -1;
    if (!findAllPosForVisiblePos(srcPage, srcSlot, &allSrcPage, &allSrcSlot)
        || !findAllPosForVisiblePos(dstPage, dstSlot, &allDstPage, &allDstSlot)) {
        return {};
    }
    if (allSrcPage == allDstPage && allSrcSlot == allDstSlot) {
        return {};
    }

    const GridItem src = m_allPages.at(allSrcPage).at(allSrcSlot);
    const GridItem dst = m_allPages.at(allDstPage).at(allDstSlot);

    if (src.isFolder) {
        movePageItem(srcPage, srcSlot, dstPage, dstSlot);
        compactEmptyPages();
        return {};
    }

    QString resultFolderId;
    if (!dst.isFolder) {
        resultFolderId = generateFolderId();
        FolderEntry folder;
        folder.id = resultFolderId;
        folder.name = QStringLiteral("Folder");
        folder.appIds = {dst.id, src.id};

        m_folders.insert(resultFolderId, folder);
        m_allPages[allDstPage][allDstSlot] = GridItem{true, resultFolderId, false};
        if (m_freePlacement) {
            m_allPages[allSrcPage][allSrcSlot] = GridItem{false, QString(), true};
        } else {
            m_allPages[allSrcPage].removeAt(allSrcSlot);
        }
    } else {
        auto it = m_folders.find(dst.id);
        if (it == m_folders.end()) {
            return {};
        }
        if (!it->appIds.contains(src.id)) {
            it->appIds.append(src.id);
        }
        if (m_freePlacement) {
            m_allPages[allSrcPage][allSrcSlot] = GridItem{false, QString(), true};
        } else {
            m_allPages[allSrcPage].removeAt(allSrcSlot);
        }
        resultFolderId = dst.id;
    }

    compactEmptyPages();
    return resultFolderId;
}

void AppListModel::compactEmptyPages()
{
    for (int p = m_allPages.size() - 1; p >= 0; --p) {
        QVector<GridItem> &page = m_allPages[p];
        int lastNonEmpty = -1;
        for (int i = page.size() - 1; i >= 0; --i) {
            if (!isEmptyGridItem(page.at(i))) {
                lastNonEmpty = i;
                break;
            }
        }
        if (lastNonEmpty < 0) {
            m_allPages.removeAt(p);
        } else if (lastNonEmpty + 1 < page.size()) {
            page.resize(lastNonEmpty + 1);
        }
    }
    if (m_allPages.isEmpty()) {
        m_allPages.append(QVector<GridItem>{});
    }
    normalizeAllPages();
    rebuildVisibleGrid();
    saveLayout();
    notifyGridChanged();
}

void AppListModel::moveGridItem(int fromIndex, int toIndex)
{
    if (fromIndex < 0 || toIndex < 0 || fromIndex == toIndex) {
        return;
    }
    auto flatToPage = [&](int flat, int *outP, int *outS) -> bool {
        int rem = flat;
        for (int p = 0; p < m_visiblePages.size(); ++p) {
            if (rem < m_visiblePages.at(p).size()) {
                *outP = p;
                *outS = rem;
                return true;
            }
            rem -= m_visiblePages.at(p).size();
        }
        return false;
    };
    int fp = -1, fs = -1, tp = -1, ts = -1;
    if (flatToPage(fromIndex, &fp, &fs) && flatToPage(toIndex, &tp, &ts)) {
        movePageItem(fp, fs, tp, ts);
        compactEmptyPages();
    }
}

QString AppListModel::dropOntoGridItem(int sourceIndex, int targetIndex)
{
    if (sourceIndex < 0 || targetIndex < 0 || sourceIndex == targetIndex) {
        return {};
    }
    auto flatToPage = [&](int flat, int *outP, int *outS) -> bool {
        int rem = flat;
        for (int p = 0; p < m_visiblePages.size(); ++p) {
            if (rem < m_visiblePages.at(p).size()) {
                *outP = p;
                *outS = rem;
                return true;
            }
            rem -= m_visiblePages.at(p).size();
        }
        return false;
    };
    int sp = -1, ss = -1, dp = -1, ds = -1;
    if (flatToPage(sourceIndex, &sp, &ss) && flatToPage(targetIndex, &dp, &ds)) {
        return dropOntoPageItem(sp, ss, dp, ds);
    }
    return {};
}

void AppListModel::renameFolder(const QString &folderId, const QString &newName)
{
    auto it = m_folders.find(folderId);
    if (it == m_folders.end()) {
        return;
    }
    QString trimmed = newName.trimmed();
    if (trimmed.isEmpty()) {
        trimmed = QStringLiteral("Folder");
    }
    if (it->name == trimmed) {
        return;
    }
    it->name = trimmed;
    saveLayout();
    rebuildVisibleGrid();
    notifyGridChanged();
}

void AppListModel::moveFolderApp(const QString &folderId, int fromIndex, int toIndex)
{
    auto it = m_folders.find(folderId);
    if (it == m_folders.end() || fromIndex == toIndex) {
        return;
    }

    QVector<int> visibleRawIndices;
    visibleRawIndices.reserve(it->appIds.size());
    for (int i = 0; i < it->appIds.size(); ++i) {
        if (!isAppHiddenFromGrid(it->appIds.at(i)) && m_appIndexById.contains(it->appIds.at(i))) {
            visibleRawIndices.append(i);
        }
    }
    if (fromIndex < 0 || fromIndex >= visibleRawIndices.size()
        || toIndex < 0 || toIndex >= visibleRawIndices.size()) {
        return;
    }

    it->appIds.move(visibleRawIndices.at(fromIndex), visibleRawIndices.at(toIndex));
    saveLayout();
    rebuildVisibleGrid();
    notifyGridChanged();
}

void AppListModel::removeAppFromFolder(const QString &folderId, const QString &appId, int targetPage)
{
    auto it = m_folders.find(folderId);
    if (it == m_folders.end()) {
        return;
    }
    if (!it->appIds.removeOne(appId)) {
        return;
    }

    int folderPage = -1;
    int folderSlot = -1;
    for (int p = 0; p < m_allPages.size(); ++p) {
        for (int s = 0; s < m_allPages.at(p).size(); ++s) {
            if (m_allPages.at(p).at(s).isFolder && m_allPages.at(p).at(s).id == folderId) {
                folderPage = p;
                folderSlot = s;
                break;
            }
        }
        if (folderPage >= 0) {
            break;
        }
    }

    // Dissolve folder only when 0 apps remain
    if (it->appIds.isEmpty()) {
        m_folders.erase(it);
        if (folderPage >= 0 && folderSlot >= 0) {
            if (m_freePlacement) {
                m_allPages[folderPage][folderSlot] = GridItem{false, QString(), true};
            } else {
                m_allPages[folderPage].removeAt(folderSlot);
            }
        }
    }

    // Place the removed app on targetPage / folderPage if room, or next page with room / new page
    int resolvedTargetPage = targetPage;
    if (m_freePlacement && !m_foldersDisabled && targetPage >= 0 && targetPage < m_visiblePageToRawPage.size()) {
        resolvedTargetPage = m_visiblePageToRawPage.at(targetPage);
    }

    int destPage = -1;
    if (resolvedTargetPage >= 0 && resolvedTargetPage < m_allPages.size()
        && visibleItemCountInRawPage(m_allPages.at(resolvedTargetPage)) < m_maxItemsPerPage) {
        destPage = resolvedTargetPage;
    } else if (folderPage >= 0) {
        for (int p = folderPage; p < m_allPages.size(); ++p) {
            if (visibleItemCountInRawPage(m_allPages.at(p)) < m_maxItemsPerPage) {
                destPage = p;
                break;
            }
        }
    }
    if (destPage < 0) {
        m_allPages.append(QVector<GridItem>{});
        destPage = m_allPages.size() - 1;
    }

    if (m_freePlacement) {
        bool placedInEmpty = false;
        const int scanLimit = qMin(m_allPages.at(destPage).size(), m_maxItemsPerPage);
        for (int s = 0; s < scanLimit; ++s) {
            if (isEmptyGridItem(m_allPages.at(destPage).at(s))) {
                m_allPages[destPage][s] = GridItem{false, appId, false};
                placedInEmpty = true;
                break;
            }
        }
        if (!placedInEmpty) {
            m_allPages[destPage].append(GridItem{false, appId, false});
        }
    } else if (destPage == folderPage && folderSlot >= 0 && folderSlot + 1 <= m_allPages.at(destPage).size()) {
        m_allPages[destPage].insert(folderSlot + 1, GridItem{false, appId, false});
    } else {
        m_allPages[destPage].append(GridItem{false, appId, false});
    }

    compactEmptyPages();
}

QString AppListModel::createFolderWithApp(int page, int slot, const QString &name)
{
    if (m_foldersDisabled) {
        return {};
    }
    int allPage = -1;
    int allSlot = -1;
    if (!findAllPosForVisiblePos(page, slot, &allPage, &allSlot)) {
        return {};
    }
    const GridItem &item = m_allPages.at(allPage).at(allSlot);
    if (item.isFolder || isEmptyGridItem(item) || !isGridItemVisible(item)) {
        return {};
    }

    const QString folderId = generateFolderId();
    const QString trimmedName = name.trimmed();
    FolderEntry folder;
    folder.id = folderId;
    folder.name = trimmedName.isEmpty() ? QStringLiteral("Folder") : trimmedName;
    folder.appIds = {item.id};

    m_folders.insert(folderId, folder);
    m_allPages[allPage][allSlot] = GridItem{true, folderId, false};

    compactEmptyPages();
    return folderId;
}

bool AppListModel::addAppToFolder(int page, int slot, const QString &folderId)
{
    if (m_foldersDisabled) {
        return false;
    }
    auto it = m_folders.find(folderId);
    if (it == m_folders.end()) {
        return false;
    }
    int allPage = -1;
    int allSlot = -1;
    if (!findAllPosForVisiblePos(page, slot, &allPage, &allSlot)) {
        return false;
    }
    const GridItem item = m_allPages.at(allPage).at(allSlot);
    if (item.isFolder || isEmptyGridItem(item) || !isGridItemVisible(item)) {
        return false;
    }

    if (!it->appIds.contains(item.id)) {
        it->appIds.append(item.id);
    }
    if (m_freePlacement) {
        m_allPages[allPage][allSlot] = GridItem{false, QString(), true};
    } else {
        m_allPages[allPage].removeAt(allSlot);
    }

    compactEmptyPages();
    return true;
}

bool AppListModel::dissolveFolder(const QString &folderId)
{
    auto it = m_folders.find(folderId);
    if (it == m_folders.end()) {
        return false;
    }

    int folderPage = -1;
    int folderSlot = -1;
    for (int p = 0; p < m_allPages.size(); ++p) {
        for (int s = 0; s < m_allPages.at(p).size(); ++s) {
            if (m_allPages.at(p).at(s).isFolder && m_allPages.at(p).at(s).id == folderId) {
                folderPage = p;
                folderSlot = s;
                break;
            }
        }
        if (folderPage >= 0) {
            break;
        }
    }

    const QStringList rawAppIds = it->appIds;
    m_folders.erase(it);

    QStringList validAppIds;
    validAppIds.reserve(rawAppIds.size());
    for (const QString &appId : rawAppIds) {
        if (m_appIndexById.contains(appId)) {
            validAppIds.append(appId);
        }
    }

    if (validAppIds.isEmpty()) {
        if (folderPage >= 0 && folderSlot >= 0) {
            if (m_freePlacement) {
                m_allPages[folderPage][folderSlot] = GridItem{false, QString(), true};
            } else {
                m_allPages[folderPage].removeAt(folderSlot);
            }
        }
        compactEmptyPages();
        return true;
    }

    int startIdx = 0;
    if (folderPage >= 0 && folderSlot >= 0) {
        m_allPages[folderPage][folderSlot] = GridItem{false, validAppIds.first(), false};
        startIdx = 1;
    } else if (m_allPages.isEmpty()) {
        m_allPages.append(QVector<GridItem>{});
    }

    const int searchStartPage = qMax(0, folderPage);
    for (int i = startIdx; i < validAppIds.size(); ++i) {
        const GridItem appItem{false, validAppIds.at(i), false};
        bool placed = false;
        for (int p = searchStartPage; p < m_allPages.size(); ++p) {
            if (visibleItemCountInRawPage(m_allPages.at(p)) >= m_maxItemsPerPage) {
                continue;
            }
            if (m_freePlacement) {
                const int scanLimit = qMin(m_allPages.at(p).size(), m_maxItemsPerPage);
                for (int s = 0; s < scanLimit; ++s) {
                    if (isEmptyGridItem(m_allPages.at(p).at(s))) {
                        m_allPages[p][s] = appItem;
                        placed = true;
                        break;
                    }
                }
                if (!placed && m_allPages.at(p).size() < m_maxItemsPerPage) {
                    m_allPages[p].append(appItem);
                    placed = true;
                }
            } else {
                if (p == folderPage && folderSlot >= 0) {
                    const int insertPos = qMin(folderSlot + i, m_allPages.at(p).size());
                    m_allPages[p].insert(insertPos, appItem);
                } else {
                    m_allPages[p].append(appItem);
                }
                placed = true;
            }
            if (placed) {
                break;
            }
        }
        if (!placed) {
            m_allPages.append(QVector<GridItem>{appItem});
        }
    }

    compactEmptyPages();
    return true;
}

QVariantList AppListModel::listFolders() const
{
    if (m_foldersDisabled) {
        return {};
    }

    struct FolderInfo {
        QString id;
        QString name;
        int appCount = 0;
    };
    QVector<FolderInfo> folders;
    folders.reserve(m_folders.size());

    for (auto it = m_folders.cbegin(); it != m_folders.cend(); ++it) {
        int visibleCount = 0;
        for (const QString &appId : it->appIds) {
            if (!isAppHiddenFromGrid(appId) && m_appIndexById.contains(appId)) {
                ++visibleCount;
            }
        }
        if (visibleCount > 0) {
            folders.append(FolderInfo{it->id, it->name, visibleCount});
        }
    }

    QCollator collator(m_activeLocale);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(folders.begin(), folders.end(), [&collator](const FolderInfo &a, const FolderInfo &b) {
        return collator.compare(a.name, b.name) < 0;
    });

    QVariantList result;
    result.reserve(folders.size());
    for (const FolderInfo &info : folders) {
        result.append(QVariantMap{
            {QStringLiteral("id"), info.id},
            {QStringLiteral("name"), info.name},
            {QStringLiteral("appCount"), info.appCount},
        });
    }
    return result;
}

void AppListModel::sortPage(int pageIndex)
{
    if (pageIndex < 0 || pageIndex >= m_visiblePages.size()) {
        return;
    }

    const int allPage = (pageIndex < m_visiblePageToRawPage.size()) ? m_visiblePageToRawPage.at(pageIndex) : -1;
    if (allPage < 0 || allPage >= m_allPages.size()) {
        return;
    }

    const QVector<GridItem> &rawPage = m_allPages.at(allPage);
    QVector<GridItem> visibleItems;
    QVector<GridItem> hiddenItems;
    visibleItems.reserve(rawPage.size());

    for (const GridItem &item : rawPage) {
        if (isEmptyGridItem(item)) {
            continue;
        }
        if (isGridItemVisible(item)) {
            visibleItems.append(item);
        } else {
            hiddenItems.append(item);
        }
    }

    if (visibleItems.isEmpty()) {
        return;
    }

    auto displayNameForItem = [this](const GridItem &item) -> QString {
        if (item.isFolder) {
            return m_folders.value(item.id).name;
        }
        const int idx = m_appIndexById.value(item.id, -1);
        return (idx >= 0) ? m_allApps.at(idx).name : item.id;
    };

    QCollator collator(m_activeLocale);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(visibleItems.begin(), visibleItems.end(), [&collator, &displayNameForItem](const GridItem &a, const GridItem &b) {
        return collator.compare(displayNameForItem(a), displayNameForItem(b)) < 0;
    });

    QVector<GridItem> sortedPage;
    sortedPage.reserve(visibleItems.size() + hiddenItems.size());
    sortedPage.append(visibleItems);
    sortedPage.append(hiddenItems);
    m_allPages[allPage] = sortedPage;

    compactEmptyPages();
}

void AppListModel::resetGridLayout()
{
    QFile::remove(layoutFilePath());
    m_folders.clear();
    m_allPages.clear();
    m_allPages.append(QVector<GridItem>{});

    for (const AppEntry &app : m_allApps) {
        if (!isAppHiddenFromGrid(app.id) && visibleItemCountInRawPage(m_allPages.last()) >= m_maxItemsPerPage) {
            m_allPages.append(QVector<GridItem>{});
        }
        m_allPages.last().append(GridItem{false, app.id, false});
    }

    rebuildVisibleGrid();
    notifyGridChanged();
}
