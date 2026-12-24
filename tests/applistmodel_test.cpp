// Unit tests for the App Grid model. Run with: ./scripts/build.sh --with-tests
#include "applistmodel.h"
#include "brand.h"
#include "overviewconfig.h"

#include <KConfig>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QTemporaryDir>

#include <cstdio>
#include <functional>

static int failures = 0;

static void check(const QString &what, const QString &actual, const QString &expected)
{
    const bool ok = actual == expected;
    if (!ok) {
        ++failures;
    }
    std::printf("[%s] %s\n", ok ? "OK" : "FAIL", qPrintable(what));
    if (!ok) {
        std::printf("       expected: %s\n       actual:   %s\n", qPrintable(expected), qPrintable(actual));
    }
}

static QString appsDir()
{
    return QDir::homePath() + QStringLiteral("/.local/share/applications/");
}

static QString layoutPath()
{
    return QDir::homePath() + QLatin1String(PlasmaPlusBrand::kLayoutRelPath);
}

static void writeFile(const QString &path, const QByteArray &data)
{
    QDir().mkpath(QFileInfo(path).path());
    QFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(data) != data.size()) {
        qFatal("cannot write %s", qPrintable(path));
    }
}

static void addApp(const QString &name, const QByteArray &extra = {})
{
    writeFile(appsDir() + name + QStringLiteral(".desktop"),
              "[Desktop Entry]\nType=Application\nExec=true\nName=" + name.toUtf8() + "\n" + extra);
}

// "A B - C" -> one page, "-" is an empty slot
static void writeLayout(const QStringList &pages)
{
    QJsonArray out;
    for (const QString &page : pages) {
        QJsonArray items;
        for (const QString &name : page.split(QLatin1Char(' '))) {
            if (name == QLatin1String("-")) {
                items.append(QJsonObject{{QStringLiteral("type"), QStringLiteral("empty")}});
            } else {
                items.append(QJsonObject{{QStringLiteral("type"), QStringLiteral("app")},
                                         {QStringLiteral("id"), name + QStringLiteral(".desktop")}});
            }
        }
        out.append(items);
    }
    writeFile(layoutPath(), QJsonDocument(QJsonObject{{QStringLiteral("pages"), out}}).toJson());
}

static QString grid(const AppListModel &model)
{
    QStringList pages;
    for (int p = 0; p < model.pageCount(); ++p) {
        QStringList items;
        for (int s = 0; s < model.pageItemCount(p); ++s) {
            const QVariantMap item = model.getPageItem(p, s);
            items.append(item.value(QStringLiteral("isEmpty")).toBool() ? QStringLiteral("-")
                                                                          : item.value(QStringLiteral("name")).toString());
        }
        while (!items.isEmpty() && items.last() == QLatin1String("-")) {
            items.removeLast();
        }
        pages.append(items.join(QLatin1Char(' ')));
    }
    return pages.join(QStringLiteral(" | "));
}

static bool waitFor(const std::function<bool()> &condition)
{
    QElapsedTimer timer;
    timer.start();
    while (!condition() && timer.elapsed() < 5000) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
    }
    return condition();
}

static void reset()
{
    QDir(QDir::homePath() + QStringLiteral("/.local")).removeRecursively();
    QDir(QDir::homePath() + QStringLiteral("/.config")).removeRecursively();
    QDir().mkpath(appsDir());
}

int main(int argc, char **argv)
{
    QTemporaryDir home;
    qputenv("HOME", home.path().toUtf8());
    qputenv("XDG_DATA_HOME", (home.path() + QStringLiteral("/.local/share")).toUtf8());
    qputenv("XDG_CONFIG_HOME", (home.path() + QStringLiteral("/.config")).toUtf8());
    qputenv("XDG_DATA_DIRS", home.path().toUtf8());
    qputenv("XDG_CURRENT_DESKTOP", "KDE");
    QCoreApplication app(argc, argv);

    {
        reset();
        QStringList names;
        for (int i = 10; i < 50; ++i) {
            names.append(QStringLiteral("a%1").arg(i));
            addApp(names.last());
        }
        const QString page = names.join(QLatin1Char(' '));
        writeLayout({page});
        AppListModel model;
        model.setMaxItemsPerPage(40);
        model.reload();
        check(QStringLiteral("a full 8x5 page survives startup"), grid(model), page);
        model.compactEmptyPages(); // what a cancelled drag does
        AppListModel second;
        second.setMaxItemsPerPage(40);
        second.reload();
        check(QStringLiteral("and is still one page after saving"), grid(second), page);
        second.setMaxItemsPerPage(24);
        check(QStringLiteral("a smaller grid spills to the next page"), QString::number(second.pageCount()), QStringLiteral("2"));
        second.setMaxItemsPerPage(40);
        check(QStringLiteral("going back restores the page"), grid(second), page);
    }
    {
        reset();
        for (const char *name : {"A", "B", "C", "D"}) {
            addApp(QLatin1String(name));
        }
        writeLayout({QStringLiteral("A B - C D")});
        AppListModel model;
        model.reload();
        check(QStringLiteral("free placement keeps gaps"), grid(model), QStringLiteral("A B - C D"));
        QFile::remove(appsDir() + QStringLiteral("B.desktop"));
        model.reload();
        check(QStringLiteral("uninstalling an app does not move its neighbours"), grid(model), QStringLiteral("A - - C D"));
        addApp(QStringLiteral("B"));
        model.reloadAsync();
        waitFor([&] { return grid(model).contains(QLatin1Char('B')); });
        check(QStringLiteral("reinstalling puts it back (async rescan)"), grid(model), QStringLiteral("A B - C D"));
        model.setFreePlacement(false);
        check(QStringLiteral("without free placement gaps close"), grid(model), QStringLiteral("A B C D"));
    }
    {
        reset();
        addApp(QStringLiteral("Plain"));
        addApp(QStringLiteral("ForKde"), "OnlyShowIn=GNOME;KDE;\n");
        addApp(QStringLiteral("GnomeOnly"), "OnlyShowIn=GNOME;\n");
        addApp(QStringLiteral("NotKde"), "NotShowIn=KDE;\n");
        addApp(QStringLiteral("Missing"), "TryExec=/nonexistent/program\n");
        addApp(QStringLiteral("Present"), "TryExec=sh\n");
        AppListModel model;
        model.reload();
        check(QStringLiteral("OnlyShowIn, NotShowIn and TryExec are honoured"), grid(model), QStringLiteral("ForKde Plain Present"));
    }
    {
        reset();
        addApp(QStringLiteral("A"));
        const QByteArray broken = "{\"pages\": [[{\"type\":\"folder\",\"name\":\"Work\"";
        writeFile(layoutPath(), broken);
        AppListModel model;
        model.reload();
        model.compactEmptyPages();
        QFile backup(layoutPath() + QStringLiteral(".bak"));
        const bool opened = backup.open(QIODevice::ReadOnly);
        check(QStringLiteral("an unreadable layout is kept as .bak"),
              opened ? QString::fromUtf8(backup.readAll()) : QString(), QString::fromUtf8(broken));
    }
    {
        reset();
        addApp(QStringLiteral("A"));
        addApp(QStringLiteral("B"));
        const QString rc = QDir::homePath() + QStringLiteral("/.config/plasma-org.kde.plasma.desktop-appletsrc");
        writeFile(rc, "[x]\nlaunchers=\n");
        AppListModel model;
        model.reload();
        check(QStringLiteral("nothing docked"), grid(model), QStringLiteral("A B"));
        writeFile(rc, "[x]\nlaunchers=applications:A.desktop\n");
        waitFor([&] { return !grid(model).contains(QLatin1Char('A')); });
        check(QStringLiteral("pinning an app to the dock hides it without a rescan"), grid(model), QStringLiteral("- B"));
    }

    {
        reset();
        for (const char *name : {"Alpha", "Alarm", "Alto", "Beta"}) {
            addApp(QLatin1String(name));
        }
        AppListModel model;
        model.reload();
        model.setFilterText(QStringLiteral("al"));
        check(QStringLiteral("search finds all matches"), QString::number(model.rowCount()), QStringLiteral("3"));
        model.setSearchOptions(2, true);
        check(QStringLiteral("search honours the result limit"), QString::number(model.rowCount()), QStringLiteral("2"));
        model.setFilterText(QString());
        check(QStringLiteral("the limit does not touch the unfiltered list"), QString::number(model.rowCount()), QStringLiteral("4"));
    }
    {
        using namespace OverviewConfig;
        KConfig file(home.path() + QStringLiteral("/options"), KConfig::SimpleConfig);
        KConfigGroup group(&file, QStringLiteral("Effect"));
        const ::OverviewConfig::OverviewConfig defaults;
        check(QStringLiteral("defaults are inside their ranges"), clampOverviewConfig(defaults) == defaults ? QStringLiteral("yes") : QStringLiteral("no"), QStringLiteral("yes"));

        // Give every option a value that differs from its default, save, and load it back
        ::OverviewConfig::OverviewConfig changed;
        for (const auto &f : kIntFields) {
            changed.*f.member = (changed.*f.member == f.max) ? f.min : f.max;
        }
        for (const auto &f : kEdgeFields) {
            changed.*f.member = EdgeAppGrid;
        }
        changed.edgeTopLeft = EdgeOverview;
        for (const auto &f : kDoubleFields) {
            changed.*f.member = f.max;
        }
        for (const auto &f : kBoolFields) {
            changed.*f.member = !(changed.*f.member);
        }
        saveOverviewConfig(group, changed);
        check(QStringLiteral("every option survives saving"), loadOverviewConfig(group) == changed ? QStringLiteral("yes") : QStringLiteral("no"), QStringLiteral("yes"));

        KConfigGroup old(&file, QStringLiteral("Old"));
        old.writeEntry("CloseOnDockClick", false);
        old.writeEntry("WorkspaceOrientation", 1);
        const auto migrated = loadOverviewConfig(old);
        check(QStringLiteral("settings of earlier versions are taken over"),
              QStringLiteral("%1 %2 %3").arg(migrated.dockClickAction).arg(migrated.panelClickAction).arg(migrated.workspaceLayoutMode),
              QStringLiteral("2 2 2"));
        // What KDE's Screen Edges page writes: top left (7) and right (2), 9 = none
        KConfigGroup kde(&file, QStringLiteral("Kde"));
        kde.writeEntry("BorderActivate", QList<int>{7, 2, 9});
        const auto edges = loadOverviewConfig(kde);
        check(QStringLiteral("choices on KDE's Screen Edges page are read"),
              QStringLiteral("%1 %2 %3").arg(edges.edgeTopLeft).arg(edges.edgeRight).arg(edges.edgeTop), QStringLiteral("1 1 0"));
        KConfigGroup wild(&file, QStringLiteral("Wild"));
        wild.writeEntry("AppGridColumns", 9999);
        check(QStringLiteral("values out of range are limited"), QString::number(loadOverviewConfig(wild).appGridColumns), QStringLiteral("10"));
    }

    std::printf("%s\n", failures == 0 ? "All unit tests passed." : "Unit tests FAILED.");
    return failures == 0 ? 0 : 1;
}
