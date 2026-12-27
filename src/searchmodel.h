#pragma once

#include "overviewconfig.h"

#include <QAbstractListModel>
#include <QPointer>
#include <QTimer>
#include <QVariant>
#include <QVector>

class AppListModel;
class QDBusPendingCallWatcher;

// Everything the search field finds, grouped into sections: applications, open windows, pages of
// System Settings, application actions, a calculation, files, commands and a web search.
class SearchModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString text READ text NOTIFY textChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)

public:
    enum Kind {
        Application,
        Window,
        SettingsPage,
        Action,
        Calculation,
        File,
        Command,
        WebSearch,
    };
    Q_ENUM(Kind)

    enum Roles {
        NameRole = Qt::UserRole + 1,
        CommentRole,
        IconRole, // icon name, or a QIcon for windows
        KindRole,
        SectionRole,
        AppIdRole,
    };

    explicit SearchModel(AppListModel *apps, QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString text() const { return m_text; }
    void setText(const QString &text);
    void setConfig(const OverviewConfig::OverviewConfig &config);

    // KWin windows to search in; only used until the next call or until the text is cleared
    Q_INVOKABLE void setWindows(const QVariantList &windows);
    Q_INVOKABLE QVariantMap get(int row) const;

    // Opens a result. Windows have to be activated by the caller.
    bool activate(int row);

Q_SIGNALS:
    void textChanged();
    void countChanged();

private:
    struct Result {
        Kind kind = Application;
        QString name = {};
        QString comment = {};
        QVariant icon = {};
        QString id = {}; // application, page, file, command or URL
        int actionIndex = -1;
        QPointer<QObject> window = {};
    };
    struct Section {
        int score = 0;
        QVector<Result> results;
    };

    void rebuild();
    Section applicationResults() const;
    Section windowResults() const;
    Section settingsResults() const;
    Section actionResults() const;
    QVector<Result> calculationResults() const;
    QVector<Result> trailingResults() const;
    void requestFiles();
    void insertFiles(const QVector<Result> &files);
    static QString sectionTitle(Kind kind);

    AppListModel *m_apps = nullptr;
    OverviewConfig::OverviewConfig m_config;
    QString m_text;
    QVector<Result> m_results;
    int m_trailingCount = 0; // rows after the files: command and web search
    QVector<QPointer<QObject>> m_windows;
    QTimer m_fileTimer;
    QDBusPendingCallWatcher *m_fileCall = nullptr;
};
