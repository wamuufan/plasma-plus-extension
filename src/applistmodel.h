#pragma once

#include <QAbstractListModel>
#include <QHash>
#include <QLocale>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

class QFileSystemWatcher;
class QTimer;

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
    bool terminal = false;
};

// Everything a .desktop scan needs or produces, so scanning can run off the compositor thread.
struct DesktopScan {
    QStringList localePrefs;
    QLocale locale;
    QStringList currentDesktops;
    QHash<QString, AppEntry> byId;
    QSet<QString> userNoDisplayIds;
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

    explicit AppListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString filterText() const { return m_filterText; }
    void setFilterText(const QString &text);

    // maxResults 0 = unlimited
    void setSearchOptions(int maxResults, bool includeHidden);

    bool hideDockedApps() const { return m_hideDockedApps; }
    void setHideDockedApps(bool hide);

    int maxItemsPerPage() const { return m_maxItemsPerPage; }
    void setMaxItemsPerPage(int count);

    bool freePlacement() const { return m_freePlacement; }
    void setFreePlacement(bool free);

    bool foldersDisabled() const { return m_foldersDisabled; }
    void setFoldersDisabled(bool disabled);

    int gridCount() const;
    int pageCount() const { return qMax(1, static_cast<int>(m_visiblePages.size())); }
    int layoutRevision() const { return m_layoutRevision; }

    // Synchronous rescan. Call once after the page size / placement settings are known.
    Q_INVOKABLE void reload();
    // Rescans on a worker thread and applies the result on the model's thread.
    void reloadAsync();
    Q_INVOKABLE bool launchAt(int row);
    Q_INVOKABLE QVariantMap get(int row) const;

    Q_INVOKABLE int pageItemCount(int pageIndex) const;
    Q_INVOKABLE QVariantMap getPageItem(int pageIndex, int slotIndex) const;
    Q_INVOKABLE QVariantMap getGridItem(int index) const;
    Q_INVOKABLE QVariantList getFolderApps(const QString &folderId) const;
    Q_INVOKABLE bool launchGridApp(int gridIndex);
    Q_INVOKABLE bool launchAppById(const QString &appId);
    Q_INVOKABLE QVariantMap movePageItem(int fromPage, int fromSlot, int toPage, int toSlot);
    Q_INVOKABLE QString dropOntoPageItem(int srcPage, int srcSlot, int dstPage, int dstSlot);
    Q_INVOKABLE void compactEmptyPages();
    Q_INVOKABLE void moveGridItem(int fromIndex, int toIndex);
    Q_INVOKABLE QString dropOntoGridItem(int sourceIndex, int targetIndex);
    Q_INVOKABLE void renameFolder(const QString &folderId, const QString &newName);
    Q_INVOKABLE void moveFolderApp(const QString &folderId, int fromIndex, int toIndex);
    Q_INVOKABLE void removeAppFromFolder(const QString &folderId, const QString &appId, int targetPage = -1);
    Q_INVOKABLE QString createFolderWithApp(int page, int slot, const QString &name = QString());
    Q_INVOKABLE bool addAppToFolder(int page, int slot, const QString &folderId);
    Q_INVOKABLE bool dissolveFolder(const QString &folderId);
    Q_INVOKABLE QVariantList listFolders() const;
    Q_INVOKABLE void sortPage(int pageIndex);
    Q_INVOKABLE void resetGridLayout();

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
    void applyScan(const DesktopScan &scan);
    void refreshHiddenApps();
    void relayout();
    bool launchEntry(const AppEntry &entry);
    void rebuildFiltered();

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
    void saveLayout() const;
    void notifyGridChanged();
    QString generateFolderId() const;
    void setupWatchers();
    void ensureConfigWatch();

    QVector<AppEntry> m_allApps;
    QHash<QString, int> m_appIndexById;
    QHash<QString, QString> m_appIdLowerToCanonical;
    QVector<int> m_filteredIndices;
    QString m_filterText;
    QStringList m_localePrefs;
    QLocale m_activeLocale;

    int m_searchMaxResults = 0;
    bool m_searchHiddenApps = true;
    bool m_hideDockedApps = true;
    int m_maxItemsPerPage = 24;
    bool m_freePlacement = true;
    bool m_foldersDisabled = false;
    QSet<QString> m_dockedAppIds;
    QSet<QString> m_menuHiddenAppIds;
    QSet<QString> m_userNoDisplayHiddenIds;
    QVector<QVector<GridItem>> m_allPages;
    QVector<QVector<GridItem>> m_visiblePages;
    QVector<int> m_visiblePageToRawPage;
    QHash<QString, FolderEntry> m_folders;
    int m_layoutRevision = 0;

    QFileSystemWatcher *m_watcher = nullptr;
    QTimer *m_reloadTimer = nullptr;
    QTimer *m_hiddenAppsTimer = nullptr;
    int m_scanGeneration = 0;
    bool m_loaded = false;
};
