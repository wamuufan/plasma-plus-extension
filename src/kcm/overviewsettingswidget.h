#pragma once

#include "overviewconfig.h"

#include <QWidget>

class QCheckBox;
class QComboBox;
class QDoubleSpinBox;
class QLabel;
class QPushButton;
class QSpinBox;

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

private:
    QComboBox *createActionCombo(QWidget *parent);
    QComboBox *createAlignmentCombo(QWidget *parent, bool vertical);
    void setComboByData(QComboBox *combo, int value);
    void emitChangedIfReady();
    void updateLayoutModeHints();
    void updateStripControlsEnabled();
    void updatePeekControlsEnabled();
    void updateWheelControlsEnabled();
    void updateSearchControlsEnabled();
    void updateCloseOnDockClickEnabled();
    void updateFolderControlsEnabled();
    void applyQuickSetup();
    void restoreStockDefaults();

    bool m_updating = false;

    // Quick System Integration
    QLabel *m_integrationStatusLabel = nullptr;
    QPushButton *m_applyQuickSetupBtn = nullptr;
    QPushButton *m_restoreStockBtn = nullptr;

    // Tab 1: Touchpad Gestures
    QComboBox *m_swipe3Up = nullptr;
    QComboBox *m_swipe3Down = nullptr;
    QComboBox *m_swipe3Left = nullptr;
    QComboBox *m_swipe3Right = nullptr;
    QComboBox *m_swipe4Up = nullptr;
    QComboBox *m_swipe4Down = nullptr;
    QComboBox *m_swipe4Left = nullptr;
    QComboBox *m_swipe4Right = nullptr;

    QDoubleSpinBox *m_swipeGain = nullptr;
    QSpinBox *m_swipeDeadzonePct = nullptr;
    QSpinBox *m_swipeCommitPct = nullptr;
    QDoubleSpinBox *m_swipeVelocity = nullptr;
    QSpinBox *m_swipeCooldownMs = nullptr;

    // Tab 2: Workspaces & Strip
    QComboBox *m_workspaceLayoutMode = nullptr;
    QLabel *m_verticalHint = nullptr;
    QPushButton *m_openVirtualDesktopsBtn = nullptr;
    QCheckBox *m_showPeeks = nullptr;
    QSpinBox *m_adjacentPeekSizePct = nullptr;
    QCheckBox *m_overviewWheelDesktop = nullptr;
    QCheckBox *m_invertOverviewWheel = nullptr;

    QCheckBox *m_showStrip = nullptr;
    QComboBox *m_stripPosition = nullptr;
    QComboBox *m_stripAlignment = nullptr;
    QSpinBox *m_stripScalePct = nullptr;
    QCheckBox *m_showWorkspaceLabels = nullptr;
    QCheckBox *m_showStripInApps = nullptr;

    // Tab 3: Layout & Behavior
    QComboBox *m_searchBarPosition = nullptr;
    QComboBox *m_searchBarAlignment = nullptr;
    QSpinBox *m_searchBarWidthPct = nullptr;

    QCheckBox *m_showWindowTitles = nullptr;
    QCheckBox *m_showWindowCloseButtons = nullptr;
    QCheckBox *m_showStageFrame = nullptr;
    QSpinBox *m_windowHeapPadding = nullptr;
    QComboBox *m_backdropClickAction = nullptr;

    QComboBox *m_panelsMode = nullptr;
    QCheckBox *m_closeOnDockClick = nullptr;
    QCheckBox *m_closeOnAppGridClick = nullptr;
    QCheckBox *m_closeOnMetaNumber = nullptr;
    QCheckBox *m_doubleTapMetaApps = nullptr;

    // Tab 4: App Grid & Folders
    QComboBox *m_appGridOrientation = nullptr;
    QComboBox *m_appGridScrollAxis = nullptr;
    QComboBox *m_appGridHAlignment = nullptr;
    QComboBox *m_appGridVAlignment = nullptr;
    QSpinBox *m_appGridWidthPct = nullptr;
    QSpinBox *m_appGridHeightPct = nullptr;
    QSpinBox *m_gridCols = nullptr;
    QSpinBox *m_gridRows = nullptr;
    QSpinBox *m_appGridIconScalePct = nullptr;
    QCheckBox *m_showAppLabels = nullptr;
    QComboBox *m_pageDotsPosition = nullptr;
    QCheckBox *m_hideDockedApps = nullptr;
    QCheckBox *m_appGridFreePlacement = nullptr;
    QCheckBox *m_showSortPageContextMenu = nullptr;

    QComboBox *m_folderMode = nullptr;
    QComboBox *m_folderPopupPosition = nullptr;
    QSpinBox *m_folderCols = nullptr;
    QSpinBox *m_folderRows = nullptr;
    QComboBox *m_folderViewMode = nullptr;
    QPushButton *m_resetLayoutBtn = nullptr;
};
