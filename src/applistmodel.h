#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QLocale>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QThreadPool>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

class QFileSystemWatcher;
class QTimer;

// A [Desktop Action ...] of a .desktop file, e.g. "New Private Window"
struct AppAction {
    QString name;
    QString iconName;
    QString execLine;
    QString nameFolded;

    bool operator==(const AppAction &other) const = default;
};

struct AppEntry {
    QString id;
    QString name;
    QString genericName;
    QString comment;
    QString iconName;
    QString execLine;
    QString filePath;
    QString workingDir;
    QString searchBlob;
    QString nameFolded;
    QString cNameFolded;
    QString wmClass;
    QStringList categories;
    QVector<AppAction> actions;
    bool terminal = false;

    bool operator==(const AppEntry &other) const = default;
};

// Everything a .desktop scan needs or produces, so scanning can run off the compositor thread.
struct DesktopScan {
    QStringList localePrefs;
    QLocale locale;
    QStringList currentDesktops;
    QHash<QString, AppEntry> byId;
    QHash<QString, AppEntry> settingsById; // pages of System Settings
    QSet<QString> userNoDisplayIds;
    QStringList watchDirs;
};

// How well an entry matches a search; higher is better
struct SearchHit {
    int index = -1;
    int score = 0;
};

struct FolderEntry {
    QString id;
    QString name;
    QStringList appIds;
};

struct GridItem {
    bool isFolder = false;
    QString id;
    bool isEmpty = false;
};

inline bool isEmptyGridItem(const GridItem &item)
{
    return item.isEmpty || (!item.isFolder && item.id.isEmpty());
}

class AppListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString filterText READ filterText WRITE setFilterText NOTIFY filterTextChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int gridCount READ gridCount NOTIFY gridLayoutChanged)
    Q_PROPERTY(int pageCount READ pageCount NOTIFY gridLayoutChanged)
    Q_PROPERTY(int layoutRevision READ layoutRevision NOTIFY gridLayoutChanged)
    Q_PROPERTY(bool freePlacement READ freePlacement NOTIFY gridLayoutChanged)

public:
    enum Roles {
        NameRole = Qt::UserRole + 1,
        GenericNameRole,
        CommentRole,
        IconNameRole,
        ExecRole,
        AppIdRole,
    };

    // Settings of the grid. Applied together so that the layout is only rebuilt once.
    struct GridOptions {
        bool hideDockedApps = true;
        int maxItemsPerPage = 24;
        bool freePlacement = true;
        bool foldersDisabled = false;
        bool autoNameFolders = true;

        bool operator==(const GridOptions &other) const = default;
    };
    struct SearchOptions {
        int maxResults = 0; // 0 = unlimited
        bool includeHidden = true;
        bool fuzzy = true;
        bool rankByUsage = true;

        bool operator==(const SearchOptions &other) const = default;
    };

    explicit AppListModel(QObject *parent = nullptr);
    ~AppListModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString filterText() const { return m_filterText; }
    void setFilterText(const QString &text);

    const SearchOptions &searchOptions() const { return m_searchOptions; }
    void setSearchOptions(const SearchOptions &options);

    GridOptions gridOptions() const;
    void setGridOptions(const GridOptions &options);
    bool freePlacement() const { return m_freePlacement; }

    // Search over applications (best first) and over the pages of System Settings
    QVector<SearchHit> searchApps(const QString &text) const;
    QVector<SearchHit> searchSettingsPages(const QString &text) const;
    const QVector<AppEntry> &apps() const { return m_allApps; }
    const QVector<AppEntry> &settingsPages() const { return m_settingsPages; }
    QString foldText(const QString &text) const;
    int scoreText(const QString &foldedText, const QString &foldedNeedle) const;
    bool isUserHidden(const QString &appId) const;
    bool launchAction(const QString &appId, int actionIndex);
    bool launchSettingsPage(const QString &pageId);
    bool launchCommand(const QString &commandLine);

    int gridCount() const;
    int pageCount() const { return qMax(1, static_cast<int>(m_visiblePages.size())); }
    int layoutRevision() const { return m_layoutRevision; }

    // Synchronous rescan. Call once after the page size / placement settings are known.
    Q_INVOKABLE void reload();
    // Rescans on a worker thread and applies the result on the model's thread. The layout file is
    // read again even if no application changed when rereadLayout is set.
    void reloadAsync(bool rereadLayout = false);
    // Writes a pending layout change to disk and waits for it
    void flushPendingWrites();
    Q_INVOKABLE QVariantMap get(int row) const;

    Q_INVOKABLE int pageItemCount(int pageIndex) const;
    Q_INVOKABLE QVariantMap getPageItem(int pageIndex, int slotIndex) const;
    Q_INVOKABLE QVariantList getFolderApps(const QString &folderId) const;
    Q_INVOKABLE bool launchAppById(const QString &appId);
    Q_INVOKABLE QVariantMap movePageItem(int fromPage, int fromSlot, int toPage, int toSlot);
    Q_INVOKABLE QString dropOntoPageItem(int srcPage, int srcSlot, int dstPage, int dstSlot);
    Q_INVOKABLE void compactEmptyPages();
    Q_INVOKABLE void renameFolder(const QString &folderId, const QString &newName);
    Q_INVOKABLE void moveFolderApp(const QString &folderId, int fromIndex, int toIndex);
    Q_INVOKABLE void removeAppFromFolder(const QString &folderId, const QString &appId, int targetPage = -1);
    Q_INVOKABLE QString createFolderWithApp(int page, int slot, const QString &name = QString());
    Q_INVOKABLE bool addAppToFolder(int page, int slot, const QString &folderId);
    Q_INVOKABLE bool dissolveFolder(const QString &folderId);
    Q_INVOKABLE QVariantList listFolders() const;
    Q_INVOKABLE QString folderName(const QString &folderId) const;
    Q_INVOKABLE void sortPage(int pageIndex);
    Q_INVOKABLE void hideApp(const QString &appId);
    Q_INVOKABLE void unhideAllApps();
    Q_INVOKABLE int userHiddenCount() const { return m_layoutHiddenIds.size(); }

    // Names and icons of the [Desktop Action ...] entries of an application
    Q_INVOKABLE QVariantList appActions(const QString &appId) const;
    Q_INVOKABLE bool isDocked(const QString &appId) const { return m_dockedAppIds.contains(appId); }
    // The application a window belongs to, or an empty string
    Q_INVOKABLE QString appIdForWindow(const QString &desktopFileName, const QString &resourceClass) const;

Q_SIGNALS:
    void filterTextChanged();
    void countChanged();
    void gridLayoutChanged();

private:
    static DesktopScan prepareScan();
    static void runScan(DesktopScan &scan);
    static void parseDesktopFile(const QString &filePath,
                                 const QString &desktopId,
                                 bool isUserOverrideDir,
                                 DesktopScan &scan);
    void applyScan(const DesktopScan &scan, bool rereadLayout);
    void refreshHiddenApps();
    bool launchEntry(const AppEntry &entry);
    void updateFilteredIndices();
    int scoreEntry(const AppEntry &entry, const QString &needle, const QStringList &words) const;
    QString suggestedFolderName(const QString &firstAppId, const QString &secondAppId) const;

    void loadUsage();
    void noteLaunched(const QString &appId);
    double usageOf(const QString &appId) const;
    void writeInBackground(const QString &path, const QByteArray &data);
    void writePendingLayout();

    QString layoutFilePath() const;
    void loadDockedAppIds();
    void loadMenuHiddenAppIds();
    QString matchCanonicalAppId(const QString &candidate) const;
    bool isAppHiddenFromGrid(const QString &appId) const;
    bool isGridItemVisible(const GridItem &item) const;
    int visibleItemCountInRawPage(const QVector<GridItem> &rawPage) const;
    void normalizeAllPages();
    bool findAllPosForVisiblePos(int visPage, int visSlot, int *outAllPage, int *outAllSlot) const;
    bool findVisiblePosForItem(const GridItem &item, int *outVisPage, int *outVisSlot) const;
    QVariantMap buildItemMap(const GridItem &item) const;
    void rebuildVisibleGrid();
    void loadAndReconcileLayout();
    void saveLayout();
    void notifyGridChanged();
    QString generateFolderId() const;
    void setupWatchers();
    void ensureConfigWatch();

    QVector<AppEntry> m_allApps;
    QVector<AppEntry> m_settingsPages;
    QHash<QString, int> m_appIndexById;
    QHash<QString, QString> m_appIdLowerToCanonical;
    QHash<QString, QString> m_appIdByWmClass;
    QVector<int> m_filteredIndices;
    QString m_filterText;
    QStringList m_localePrefs;
    QLocale m_activeLocale;

    SearchOptions m_searchOptions;
    bool m_hideDockedApps = true;
    int m_maxItemsPerPage = 24;
    bool m_freePlacement = true;
    bool m_foldersDisabled = false;
    bool m_autoNameFolders = true;
    QSet<QString> m_dockedAppIds;
    QSet<QString> m_menuHiddenAppIds;
    QSet<QString> m_userNoDisplayHiddenIds;
    QSet<QString> m_layoutHiddenIds; // hidden from the App Grid's own menu

    // How often applications are started. The score halves every 30 days.
    struct Usage {
        double score = 0.0;
        qint64 last = 0; // seconds since the epoch
    };
    QHash<QString, Usage> m_usage;
    bool m_usageLoaded = false;
    QVector<QVector<GridItem>> m_allPages;
    QVector<QVector<GridItem>> m_visiblePages;
    QVector<int> m_visiblePageToRawPage;
    QHash<QString, FolderEntry> m_folders;
    int m_layoutRevision = 0;

    QFileSystemWatcher *m_watcher = nullptr;
    QTimer *m_reloadTimer = nullptr;
    QTimer *m_hiddenAppsTimer = nullptr;
    QTimer *m_saveTimer = nullptr;
    QByteArray m_pendingLayout;
    QThreadPool m_writer; // one thread, so that writes keep their order
    int m_scanGeneration = 0;
    bool m_rereadLayout = false;
    bool m_loaded = false;
};
