#include "searchmodel.h"
#include "applistmodel.h"
#include "calculator.h"

#include <KShell>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QGuiApplication>
#include <QClipboard>
#include <QIcon>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <array>

using namespace OverviewConfig;

namespace
{

// KDE's file index as a separate process. It is started on demand and speaks the KRunner protocol,
// so nothing of the index is ever loaded into KWin.
QDBusMessage fileRunnerCall(const QString &method)
{
    return QDBusMessage::createMethodCall(QStringLiteral("org.kde.runners.baloo"),
                                          QStringLiteral("/runner"),
                                          QStringLiteral("org.kde.krunner1"),
                                          method);
}

QString webSearchUrl(int engine, const QString &text)
{
    const QString query = QString::fromLatin1(QUrl::toPercentEncoding(text));
    switch (engine) {
    case WebSearchDuckDuckGo:
        return QStringLiteral("https://duckduckgo.com/?q=") + query;
    case WebSearchGoogle:
        return QStringLiteral("https://www.google.com/search?q=") + query;
    case WebSearchBing:
        return QStringLiteral("https://www.bing.com/search?q=") + query;
    case WebSearchStartpage:
        return QStringLiteral("https://www.startpage.com/do/search?q=") + query;
    case WebSearchBrave:
        return QStringLiteral("https://search.brave.com/search?q=") + query;
    default:
        return {};
    }
}

QString shortPath(const QString &path)
{
    return KShell::tildeCollapse(path);
}

void copyToClipboard(const QString &text)
{
    if (QClipboard *clipboard = QGuiApplication::clipboard()) {
        clipboard->setText(text);
    }
    // KWin's own clipboard does not outlive its owner everywhere; Klipper keeps it
    QDBusMessage msg = QDBusMessage::createMethodCall(QStringLiteral("org.kde.klipper"),
                                                      QStringLiteral("/klipper"),
                                                      QStringLiteral("org.kde.klipper.klipper"),
                                                      QStringLiteral("setClipboardContents"));
    msg.setAutoStartService(false);
    msg << text;
    QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
}

} // namespace

SearchModel::SearchModel(AppListModel *apps, QObject *parent)
    : QAbstractListModel(parent)
    , m_apps(apps)
{
    m_fileTimer.setSingleShot(true);
    m_fileTimer.setInterval(150);
    connect(&m_fileTimer, &QTimer::timeout, this, &SearchModel::requestFiles);
    // Results name applications by ID, so a change of the list only needs a new search
    connect(m_apps, &QAbstractItemModel::modelReset, this, [this]() {
        if (!m_text.isEmpty()) {
            rebuild();
        }
    });
}

int SearchModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_results.size();
}

QVariant SearchModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() < 0 || index.row() >= m_results.size()) {
        return {};
    }
    const Result &result = m_results.at(index.row());
    switch (role) {
    case Qt::DisplayRole:
    case NameRole:
        return result.name;
    case CommentRole:
        return result.comment;
    case Qt::DecorationRole:
    case IconRole:
        return result.icon;
    case KindRole:
        return result.kind;
    case SectionRole:
        return sectionTitle(result.kind);
    case AppIdRole:
        return result.kind == Application || result.kind == Action ? result.id : QString();
    default:
        return {};
    }
}

QHash<int, QByteArray> SearchModel::roleNames() const
{
    return {
        {NameRole, "name"},
        {CommentRole, "comment"},
        {IconRole, "iconSource"},
        {KindRole, "kind"},
        {SectionRole, "sectionTitle"},
        {AppIdRole, "appId"},
    };
}

QString SearchModel::sectionTitle(Kind kind)
{
    switch (kind) {
    case Application:
        return QStringLiteral("Applications");
    case Window:
        return QStringLiteral("Open Windows");
    case SettingsPage:
        return QStringLiteral("Settings");
    case Action:
        return QStringLiteral("Actions");
    case Calculation:
        return QStringLiteral("Calculator");
    case File:
        return QStringLiteral("Files");
    case Command:
        return QStringLiteral("Command");
    case WebSearch:
        return QStringLiteral("Web");
    }
    return {};
}

void SearchModel::setText(const QString &text)
{
    if (m_text == text) {
        return;
    }
    m_text = text;
    Q_EMIT textChanged();
    if (m_text.isEmpty()) {
        m_windows.clear();
    }
    rebuild();
}

void SearchModel::setConfig(const ::OverviewConfig::OverviewConfig &config)
{
    m_config = config;
}

void SearchModel::setWindows(const QVariantList &windows)
{
    m_windows.clear();
    m_windows.reserve(windows.size());
    for (const QVariant &window : windows) {
        if (QObject *object = window.value<QObject *>()) {
            m_windows.append(object);
        }
    }
    if (!m_text.isEmpty()) {
        rebuild();
    }
}

void SearchModel::rebuild()
{
    m_fileTimer.stop();
    if (m_fileCall) {
        m_fileCall->deleteLater(); // the answer to an older text is of no use
        m_fileCall = nullptr;
    }

    beginResetModel();
    m_results.clear();
    m_trailingCount = 0;
    const QString text = m_text.trimmed();
    if (!text.isEmpty()) {
        m_results = calculationResults();
        // The kind with the best match comes first; on a tie the order below decides
        std::array<Section, 4> sections = {applicationResults(), windowResults(), settingsResults(), actionResults()};
        std::stable_sort(sections.begin(), sections.end(), [](const Section &a, const Section &b) { return a.score > b.score; });
        for (const Section &section : sections) {
            m_results += section.results;
        }
        const QVector<Result> trailing = trailingResults();
        m_trailingCount = trailing.size();
        m_results += trailing;
        if (m_config.searchFiles && text.size() >= 3) {
            m_fileTimer.start();
        }
    }
    endResetModel();
    Q_EMIT countChanged();
}

SearchModel::Section SearchModel::applicationResults() const
{
    Section section;
    const QVector<SearchHit> hits = m_apps->searchApps(m_text);
    for (const SearchHit &hit : hits) {
        const AppEntry &app = m_apps->apps().at(hit.index);
        section.results.append({.kind = Application,
                                .name = app.name,
                                .comment = app.comment.isEmpty() ? app.genericName : app.comment,
                                .icon = app.iconName,
                                .id = app.id});
        section.score = qMax(section.score, hit.score);
    }
    return section;
}

SearchModel::Section SearchModel::windowResults() const
{
    Section section;
    const QString needle = m_apps->foldText(m_text.trimmed());
    if (!m_config.searchWindows || needle.size() < 2) {
        return section;
    }
    struct Ranked {
        int score;
        Result result;
    };
    QVector<Ranked> ranked;
    for (const QPointer<QObject> &window : m_windows) {
        if (!window) {
            continue;
        }
        const QString caption = window->property("caption").toString();
        const QString resourceClass = window->property("resourceClass").toString();
        const QString appId = m_apps->appIdForWindow(window->property("desktopFileName").toString(), resourceClass);
        const auto app = std::find_if(m_apps->apps().cbegin(), m_apps->apps().cend(), [&appId](const AppEntry &entry) { return entry.id == appId; });
        const QString appName = app != m_apps->apps().cend() ? app->name : resourceClass;
        const int score = qMax(m_apps->scoreText(m_apps->foldText(caption), needle), m_apps->scoreText(m_apps->foldText(appName), needle));
        if (score > 0) {
            // One step below, so that an application of the same name stays on top
            ranked.append({score - 1, {.kind = Window, .name = caption.isEmpty() ? appName : caption, .comment = appName, .icon = window->property("icon"), .window = window}});
        }
    }
    std::stable_sort(ranked.begin(), ranked.end(), [](const Ranked &a, const Ranked &b) { return a.score > b.score; });
    for (const Ranked &entry : std::as_const(ranked)) {
        if (section.results.size() >= m_config.searchSectionLimit) {
            break;
        }
        section.results.append(entry.result);
        section.score = qMax(section.score, entry.score);
    }
    return section;
}

SearchModel::Section SearchModel::settingsResults() const
{
    Section section;
    if (!m_config.searchSettings) {
        return section;
    }
    const QVector<SearchHit> hits = m_apps->searchSettingsPages(m_text);
    for (const SearchHit &hit : hits) {
        if (section.results.size() >= m_config.searchSectionLimit) {
            break;
        }
        const AppEntry &page = m_apps->settingsPages().at(hit.index);
        section.results.append({.kind = SettingsPage, .name = page.name, .comment = page.comment, .icon = page.iconName, .id = page.id});
        section.score = qMax(section.score, hit.score - 2);
    }
    return section;
}

SearchModel::Section SearchModel::actionResults() const
{
    Section section;
    const QString needle = m_apps->foldText(m_text.trimmed());
    if (!m_config.searchActions || needle.size() < 3) {
        return section;
    }
    for (const AppEntry &app : m_apps->apps()) {
        for (int i = 0; i < app.actions.size(); ++i) {
            if (section.results.size() >= m_config.searchSectionLimit) {
                return section;
            }
            const AppAction &action = app.actions.at(i);
            // Also finds "firefox private": the words may be in either name
            const int score = m_apps->scoreText(action.nameFolded, needle) > 0
                ? m_apps->scoreText(action.nameFolded, needle)
                : m_apps->scoreText(app.nameFolded + QLatin1Char(' ') + action.nameFolded, needle);
            if (score <= 0 || m_apps->scoreText(app.nameFolded, needle) > 0) {
                continue; // a search for the application itself should not list all of its actions
            }
            section.results.append({.kind = Action,
                                    .name = action.name,
                                    .comment = app.name,
                                    .icon = action.iconName.isEmpty() ? app.iconName : action.iconName,
                                    .id = app.id,
                                    .actionIndex = i});
            section.score = qMax(section.score, score - 3);
        }
    }
    return section;
}

QVector<SearchModel::Result> SearchModel::calculationResults() const
{
    if (!m_config.searchCalculator) {
        return {};
    }
    const std::optional<double> value = Calculator::evaluate(m_text);
    if (!value) {
        return {};
    }
    const QString result = Calculator::format(*value);
    return {{.kind = Calculation,
             .name = m_text.trimmed() + QStringLiteral(" = ") + result,
             .comment = QStringLiteral("Copy to the clipboard"),
             .icon = QStringLiteral("accessories-calculator"),
             .id = result}};
}

QVector<SearchModel::Result> SearchModel::trailingResults() const
{
    QVector<Result> results;
    const QString text = m_text.trimmed();
    if (m_config.searchCommands) {
        KShell::Errors error = KShell::NoError;
        const QStringList args = KShell::splitArgs(text, KShell::TildeExpand, &error);
        if (error == KShell::NoError && !args.isEmpty() && !QStandardPaths::findExecutable(args.first()).isEmpty()) {
            results.append({.kind = Command,
                            .name = QStringLiteral("Run \"%1\"").arg(text),
                            .comment = QStandardPaths::findExecutable(args.first()),
                            .icon = QStringLiteral("system-run"),
                            .id = text});
        }
    }
    const QString url = webSearchUrl(m_config.searchWebEngine, text);
    if (!url.isEmpty()) {
        results.append({.kind = WebSearch,
                        .name = QStringLiteral("Search the web for \"%1\"").arg(text),
                        .comment = QUrl(url).host(),
                        .icon = QStringLiteral("internet-web-browser"),
                        .id = url});
    }
    return results;
}

void SearchModel::requestFiles()
{
    QDBusMessage msg = fileRunnerCall(QStringLiteral("Match"));
    msg << m_text.trimmed();
    m_fileCall = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg, 4000), this);
    connect(m_fileCall, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *watcher) {
        watcher->deleteLater();
        if (watcher != m_fileCall) {
            return;
        }
        m_fileCall = nullptr;

        // a(sssida{sv}): id, name, icon, category, relevance, properties
        const QDBusMessage reply = watcher->reply();
        const QString signature = reply.signature();
        if (reply.type() != QDBusMessage::ReplyMessage
            || (signature != QLatin1String("a(sssida{sv})") && signature != QLatin1String("a(sssuda{sv})"))) {
            return;
        }
        struct Match {
            double relevance;
            Result result;
        };
        QVector<Match> matches;
        const QDBusArgument arg = reply.arguments().constFirst().value<QDBusArgument>();
        arg.beginArray();
        while (!arg.atEnd()) {
            QString id;
            QString name;
            QString icon;
            double relevance = 0.0;
            QVariantMap properties;
            arg.beginStructure();
            arg >> id >> name >> icon;
            if (signature.at(5) == QLatin1Char('i')) {
                int category = 0;
                arg >> category;
            } else {
                uint category = 0;
                arg >> category;
            }
            arg >> relevance >> properties;
            arg.endStructure();
            const QString subtext = properties.value(QStringLiteral("subtext")).toString();
            matches.append({relevance, {.kind = File, .name = name, .comment = shortPath(subtext), .icon = icon, .id = id}});
        }
        arg.endArray();

        std::stable_sort(matches.begin(), matches.end(), [](const Match &a, const Match &b) { return a.relevance > b.relevance; });
        QVector<Result> files;
        for (const Match &match : std::as_const(matches)) {
            const bool known = std::any_of(files.cbegin(), files.cend(), [&match](const Result &file) { return file.id == match.result.id; });
            if (!known && files.size() < m_config.searchSectionLimit) {
                files.append(match.result);
            }
        }
        insertFiles(files);
    });
}

// Added below what is already there, so that nothing moves while the user is reading
void SearchModel::insertFiles(const QVector<Result> &files)
{
    if (files.isEmpty()) {
        return;
    }
    const int first = m_results.size() - m_trailingCount;
    beginInsertRows({}, first, first + files.size() - 1);
    for (int i = 0; i < files.size(); ++i) {
        m_results.insert(first + i, files.at(i));
    }
    endInsertRows();
    Q_EMIT countChanged();
}

QVariantMap SearchModel::get(int row) const
{
    if (row < 0 || row >= m_results.size()) {
        return {};
    }
    const Result &result = m_results.at(row);
    return {
        {QStringLiteral("kind"), result.kind},
        {QStringLiteral("name"), result.name},
        {QStringLiteral("iconName"), result.icon},
        {QStringLiteral("appId"), result.kind == Application || result.kind == Action ? result.id : QString()},
        {QStringLiteral("window"), QVariant::fromValue(result.window.data())},
    };
}

bool SearchModel::activate(int row)
{
    if (row < 0 || row >= m_results.size()) {
        return false;
    }
    const Result result = m_results.at(row);
    switch (result.kind) {
    case Application:
        return m_apps->launchAppById(result.id);
    case Action:
        return m_apps->launchAction(result.id, result.actionIndex);
    case SettingsPage:
        return m_apps->launchSettingsPage(result.id);
    case Calculation:
        copyToClipboard(result.id);
        return true;
    case File: {
        QDBusMessage msg = fileRunnerCall(QStringLiteral("Run"));
        msg << result.id << QString();
        QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
        return true;
    }
    case Command:
        return m_apps->launchCommand(result.id);
    case WebSearch:
        return m_apps->launchCommand(QStringLiteral("xdg-open ") + KShell::quoteArg(result.id));
    case Window:
        break;
    }
    return false;
}
