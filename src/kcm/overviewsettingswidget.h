#pragma once

#include "overviewconfig.h"

#include <QList>
#include <QStringList>
#include <QWidget>

#include <functional>

class QCheckBox;
class QFormLayout;
class QLabel;
class QLineEdit;
class QListWidget;
class QListWidgetItem;
class QPushButton;
class QStackedWidget;
class QToolButton;
class QVBoxLayout;

// The settings page: page list with search on the left, one form per page on the right.
class OverviewSettingsWidget : public QWidget
{
    Q_OBJECT

public:
    explicit OverviewSettingsWidget(QWidget *parent = nullptr);

    void setConfig(const OverviewConfig::OverviewConfig &cfg);
    OverviewConfig::OverviewConfig config() const;
    void refreshIntegrationStatus();

Q_SIGNALS:
    void changed();
    void integrationRestored();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    using Cfg = OverviewConfig::OverviewConfig;

    struct CheckLine {
        QLabel *icon = nullptr;
        QLabel *text = nullptr;
        QString good;
        QString bad;
    };
    struct Choice {
        QString text;
        int value;
    };
    struct Page {
        QString title;
        QListWidgetItem *item;
    };
    struct Section {
        QString title;
        QFormLayout *form;
        QWidget *heading;
        QList<QWidget *> extras = {}; // notes and buttons
    };
    struct Row {
        int page = 0;
        int section = 0;
        QFormLayout *form = nullptr;
        QWidget *line = nullptr;
        QWidget *field = nullptr;
        QToolButton *reset = nullptr;
        QString key;
        QString searchText;
        bool advanced = false;
        bool changed = false;
        std::function<void(const Cfg &)> load;
        std::function<void(Cfg &)> store;
        std::function<bool(const Cfg &)> isDefault;
        std::function<bool(const Cfg &)> enabled; // empty = always
    };

    void addPage(const QString &title, const QString &icon);
    void addSection(const QString &title);
    QLabel *addNote(const QString &text);
    QPushButton *addButton(const QString &text, const QString &icon);
    // The returned reference is only valid until the next row is added
    Row &addRow(const char *key, const QString &label, QWidget *field);
    Row &addCheck(bool Cfg::*member, const QString &label);
    Row &addChoice(int Cfg::*member, const QString &label, const QList<Choice> &choices);
    Row &addNumber(int Cfg::*member, const QString &label, const QString &suffix, int step, const QString &zeroText = QString());
    Row &addDecimal(double Cfg::*member, const QString &label, double displayFactor, const QString &suffix, double step, int decimals);
    Row &addColor(int Cfg::*member, const QString &label);
    static const char *optionKey(int Cfg::*member);
    static const OverviewConfig::IntField *intField(int Cfg::*member);
    void keepWheelForScrolling(QWidget *widget);

    void buildSetupPage();
    void updateVisibility();
    void updateRowStates();
    void onEdited();
    void resetAppGridLayout();
    void applyPreset(const std::function<void(Cfg &)> &change);
    void exportSettings();
    void importSettings();
    void applyQuickSetup();
    void restoreStockDefaults();

    Cfg m_base;
    bool m_updating = false;
    bool m_setupComplete = false;
    QList<Page> m_pages;
    QList<Section> m_sections;
    QList<Row> m_rows;

    QLineEdit *m_search = nullptr;
    QListWidget *m_nav = nullptr;
    QCheckBox *m_advanced = nullptr;
    QStackedWidget *m_stack = nullptr;
    QLabel *m_noResults = nullptr;
    QVBoxLayout *m_pageLayout = nullptr; // page being built
    QFormLayout *m_form = nullptr;

    QLabel *m_statusTitle = nullptr;
    CheckLine m_checkEffect;
    CheckLine m_checkMeta;
    CheckLine m_checkConflicts;
    QPushButton *m_applyQuickSetupBtn = nullptr;
    QPushButton *m_restoreStockBtn = nullptr;
};
