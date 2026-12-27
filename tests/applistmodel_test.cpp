// Unit tests for the App Grid model. Run with: ./scripts/build.sh --with-tests
#include "applistmodel.h"
#include "brand.h"
#include "calculator.h"
#include "overviewconfig.h"
#include "searchmodel.h"

#include <KConfig>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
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
        model.setGridOptions({.maxItemsPerPage = 40});
        model.reload();
        check(QStringLiteral("a full 8x5 page survives startup"), grid(model), page);
        model.compactEmptyPages(); // what a cancelled drag does
        model.flushPendingWrites();
        AppListModel second;
        second.setGridOptions({.maxItemsPerPage = 40});
        second.reload();
        check(QStringLiteral("and is still one page after saving"), grid(second), page);
        second.setGridOptions({.maxItemsPerPage = 24});
        check(QStringLiteral("a smaller grid spills to the next page"), QString::number(second.pageCount()), QStringLiteral("2"));
        second.setGridOptions({.maxItemsPerPage = 40});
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
        model.setGridOptions({.freePlacement = false});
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
        model.setSearchOptions({.maxResults = 2});
        check(QStringLiteral("search honours the result limit"), QString::number(model.rowCount()), QStringLiteral("2"));
        model.setFilterText(QString());
        check(QStringLiteral("the limit does not touch the unfiltered list"), QString::number(model.rowCount()), QStringLiteral("4"));
    }
    {
        reset();
        addApp(QStringLiteral("Visual Studio Code"), "StartupWMClass=code-oss\nCategories=Development;\n");
        addApp(QStringLiteral("Emoji Selector"), "Keywords=emoticon;console;\n");
        addApp(QStringLiteral("Konsole"), "Keywords=console;\nCategories=System;TerminalEmulator;\n"
                                          "Actions=win;broken;\n[Desktop Action win]\nName=New Window\nExec=true --new\n[Desktop Action broken]\nName=Broken\n");
        addApp(QStringLiteral("KDE Connect"));
        addApp(QStringLiteral("Firefox"), "Actions=priv;\n[Desktop Action priv]\nName=New Private Window\nExec=true --private\n");
        addApp(QStringLiteral("kcm_colors"), "NoDisplay=true\nKeywords=palette;\n");
        writeFile(appsDir() + QStringLiteral("kcm_mouse.desktop"),
                  "[Desktop Entry]\nType=Application\nNoDisplay=true\nExec=systemsettings kcm_mouse\nName=Mouse\nKeywords=pointer;\n");
        AppListModel model;
        model.reload();
        const auto find = [&model](const QString &text) {
            QStringList names;
            const auto hits = model.searchApps(text);
            for (const SearchHit &hit : hits) {
                names.append(model.apps().at(hit.index).name);
            }
            return names.join(QStringLiteral(", "));
        };
        check(QStringLiteral("a match in the name comes before one in the keywords"), find(QStringLiteral("con")), QStringLiteral("KDE Connect, Emoji Selector, Konsole"));
        check(QStringLiteral("initials"), find(QStringLiteral("vsc")), QStringLiteral("Visual Studio Code"));
        check(QStringLiteral("several words in any order"), find(QStringLiteral("code vis")), QStringLiteral("Visual Studio Code"));
        check(QStringLiteral("one typo is forgiven"), find(QStringLiteral("firfox")) + u'/' + find(QStringLiteral("fierfox")) + u'/' + find(QStringLiteral("konsloe")),
              QStringLiteral("Firefox/Firefox/Konsole"));
        model.setSearchOptions({.fuzzy = false});
        check(QStringLiteral("unless that is turned off"), find(QStringLiteral("firfox")), QString());
        addApp(QStringLiteral("viewer"), "Name=Görüntü İzleyici\n");
        model.reload();
        check(QStringLiteral("accents and the dotless i do not matter"),
              find(QStringLiteral("goruntu")) + u'/' + find(QStringLiteral("GÖRÜNTÜ")) + u'/' + find(QStringLiteral("ızleyıcı")) + u'/' + find(QStringLiteral("fırefox")),
              QStringLiteral("Görüntü İzleyici/Görüntü İzleyici/Görüntü İzleyici/Firefox"));
        check(QStringLiteral("nonsense finds nothing"), find(QStringLiteral("qqqq")) + find(QStringLiteral("***")), QString());

        check(QStringLiteral("only complete actions are offered"), QString::number(model.appActions(QStringLiteral("Konsole.desktop")).size()), QStringLiteral("1"));
        check(QStringLiteral("System Settings pages are not applications"), grid(model).contains(QStringLiteral("Mouse")) ? QStringLiteral("shown") : QStringLiteral("hidden"), QStringLiteral("hidden"));
        const auto pages = model.searchSettingsPages(QStringLiteral("pointer"));
        check(QStringLiteral("but can be searched"), pages.isEmpty() ? QString() : model.settingsPages().at(pages.first().index).name, QStringLiteral("Mouse"));

        check(QStringLiteral("windows are matched to applications"),
              model.appIdForWindow(QStringLiteral("konsole"), QString()) + u'/' + model.appIdForWindow(QString(), QStringLiteral("Code-OSS")) + u'/' + model.appIdForWindow(QStringLiteral("nothing"), QString()),
              QStringLiteral("Konsole.desktop/Visual Studio Code.desktop/"));

        model.launchAppById(QStringLiteral("Konsole.desktop"));
        check(QStringLiteral("used applications come first among equal matches"), find(QStringLiteral("con")), QStringLiteral("KDE Connect, Konsole, Emoji Selector"));
        model.flushPendingWrites();
        AppListModel later;
        later.reload();
        later.setFilterText(QStringLiteral("con"));
        check(QStringLiteral("also after a restart"), later.get(1).value(QStringLiteral("name")).toString(), QStringLiteral("Konsole"));

        SearchModel search(&model);
        const auto listed = [&search]() {
            QStringList rows;
            for (int i = 0; i < search.rowCount(); ++i) {
                rows.append(search.index(i).data(SearchModel::SectionRole).toString() + u':' + search.index(i).data(SearchModel::NameRole).toString());
            }
            return rows.join(QStringLiteral(", "));
        };
        search.setText(QStringLiteral("firefox private"));
        check(QStringLiteral("actions are found together with their application"), listed(), QStringLiteral("Actions:New Private Window"));
        search.setText(QStringLiteral("mouse"));
        check(QStringLiteral("settings are found"), listed(), QStringLiteral("Settings:Mouse"));
        search.setText(QStringLiteral("2+3*4"));
        check(QStringLiteral("a calculation"), listed(), QStringLiteral("Calculator:2+3*4 = 14"));
        QObject window;
        window.setProperty("caption", QStringLiteral("Budget 2026"));
        window.setProperty("resourceClass", QStringLiteral("office"));
        auto *closing = new QObject;
        closing->setProperty("caption", QStringLiteral("Budget old"));
        search.setText(QStringLiteral("budget"));
        search.setWindows({QVariant::fromValue(&window), QVariant::fromValue(closing)});
        check(QStringLiteral("open windows are found"), listed(), QStringLiteral("Open Windows:Budget 2026, Open Windows:Budget old"));
        delete closing;
        check(QStringLiteral("a window that was closed meanwhile is harmless"), search.get(1).value(QStringLiteral("window")).value<QObject *>() ? QStringLiteral("dangling") : QStringLiteral("null"), QStringLiteral("null"));
        search.setText(QStringLiteral("budge"));
        check(QStringLiteral("and gone with the next search"), listed(), QStringLiteral("Open Windows:Budget 2026"));
        search.setText(QString());
        check(QStringLiteral("no text, no results"), listed(), QString());
    }
    {
        reset();
        addApp(QStringLiteral("A"), "Categories=Game;\n");
        addApp(QStringLiteral("B"), "Categories=Qt;Game;\n");
        addApp(QStringLiteral("C"), "Categories=Office;\n");
        AppListModel model;
        model.reload();
        model.hideApp(QStringLiteral("C.desktop"));
        check(QStringLiteral("an application can be hidden from the grid"), grid(model), QStringLiteral("A B"));
        model.flushPendingWrites();
        AppListModel later;
        later.reload();
        check(QStringLiteral("and stays hidden"), grid(later), QStringLiteral("A B"));
        later.unhideAllApps();
        check(QStringLiteral("until it is brought back"), grid(later), QStringLiteral("A B C"));
        const QString folder = later.dropOntoPageItem(0, 0, 0, 1);
        check(QStringLiteral("a folder is named after what its applications share"), later.folderName(folder), QStringLiteral("Games"));
    }
    {
        const auto calc = [](const char *text) {
            const auto value = Calculator::evaluate(QString::fromUtf8(text));
            return value ? Calculator::format(*value) : QStringLiteral("-");
        };
        const struct {
            const char *input;
            const char *result;
        } cases[] = {
            {"1+2", "3"}, {"2*(3+4,5)^2", "112.5"}, {"-3^2", "-9"}, {"2^3^2", "512"}, {"10-4-3", "3"}, {"200*15%", "30"},
            {"sqrt(16)/2", "2"}, {"= 7/2", "3.5"}, {"2×3÷4", "1.5"}, {"0.1+0.2", "0.3"}, {"1-1", "0"},
            // Not calculations
            {"42", "-"}, {"-5", "-"}, {"firefox", "-"}, {"e", "-"}, {"1/0", "-"}, {"1+", "-"}, {"(1+2", "-"}, {"c++", "-"}, {"", "-"}, {"1 2", "-"},
        };
        QStringList wrong;
        for (const auto &c : cases) {
            if (calc(c.input) != QLatin1String(c.result)) {
                wrong.append(QStringLiteral("%1 -> %2").arg(QString::fromUtf8(c.input), calc(c.input)));
            }
        }
        check(QStringLiteral("calculator"), wrong.join(QStringLiteral(", ")), QString());
        check(QStringLiteral("deeply nested input is rejected"), calc(QByteArray(190, '(').constData()) + calc(QByteArray(190, '-').append('1').constData()), QStringLiteral("--"));
    }
    {
        // Random edits with random settings must never lose or duplicate an application
        reset();
        QStringList all;
        for (int i = 10; i < 45; ++i) {
            all.append(QStringLiteral("a%1").arg(i));
            addApp(all.last());
        }
        AppListModel model;
        model.setGridOptions({.maxItemsPerPage = 6});
        model.reload();
        QRandomGenerator random(20261226);
        const auto pick = [&random](int limit) { return random.bounded(-1, limit + 2); }; // also just outside the range
        QString problem;
        QString lastFolder;
        for (int step = 0; step < 6000 && problem.isEmpty(); ++step) {
            const int pages = model.pageCount();
            const int a = pick(pages), b = pick(6), c = pick(pages), d = pick(6);
            const int what = random.bounded(12);
            switch (what) {
            case 0:
            case 1:
            case 2:
                model.movePageItem(a, b, c, d);
                break;
            case 3:
            case 4: {
                const QString folder = model.dropOntoPageItem(a, b, c, d);
                lastFolder = folder.isEmpty() ? lastFolder : folder;
                break;
            }
            case 5: {
                const QVariantList apps = model.getFolderApps(lastFolder);
                if (!apps.isEmpty()) {
                    model.removeAppFromFolder(lastFolder, apps.at(random.bounded(apps.size())).toMap().value(QStringLiteral("id")).toString(), a);
                }
                break;
            }
            case 6:
                model.dissolveFolder(lastFolder);
                break;
            case 7:
                model.sortPage(a);
                break;
            case 8:
                model.addAppToFolder(a, b, lastFolder);
                break;
            case 9:
                model.createFolderWithApp(a, b);
                break;
            case 10:
                if (random.bounded(8) == 0) {
                    model.setGridOptions({.maxItemsPerPage = random.bounded(2, 13), .freePlacement = random.bounded(2) == 0, .foldersDisabled = random.bounded(4) == 0});
                }
                break;
            case 11:
                model.moveFolderApp(lastFolder, b, d);
                break;
            }
            QStringList seen;
            for (int p = 0; p < model.pageCount(); ++p) {
                for (int s = 0; s < model.pageItemCount(p); ++s) {
                    const QVariantMap item = model.getPageItem(p, s);
                    if (item.value(QStringLiteral("isFolder")).toBool()) {
                        const QVariantList apps = model.getFolderApps(item.value(QStringLiteral("id")).toString());
                        for (const QVariant &app : apps) {
                            seen.append(app.toMap().value(QStringLiteral("name")).toString());
                        }
                    } else if (!item.value(QStringLiteral("isEmpty")).toBool()) {
                        seen.append(item.value(QStringLiteral("name")).toString());
                    }
                }
            }
            seen.sort();
            if (seen != all) {
                problem = QStringLiteral("step %1, operation %2 (%3 %4 %5 %6): %7 applications").arg(step).arg(what).arg(a).arg(b).arg(c).arg(d).arg(seen.size());
            }
        }
        check(QStringLiteral("6000 random edits keep every application exactly once"), problem, QString());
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
        check(QStringLiteral("values out of range are limited"), QString::number(loadOverviewConfig(wild).appGridColumns), QStringLiteral("14"));
    }

    std::printf("%s\n", failures == 0 ? "All unit tests passed." : "Unit tests FAILED.");
    return failures == 0 ? 0 : 1;
}
