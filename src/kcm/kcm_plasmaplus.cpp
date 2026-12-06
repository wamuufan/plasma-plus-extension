#include "brand.h"
#include "overviewconfig.h"
#include "overviewsettingswidget.h"

#include <KCModule>
#include <KConfigGroup>
#include <KPluginFactory>
#include <KSharedConfig>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QVBoxLayout>

class PlasmaPlusKcm : public KCModule
{
    Q_OBJECT

public:
    explicit PlasmaPlusKcm(QObject *parent, const KPluginMetaData &data)
        : KCModule(parent, data)
    {
        auto *layout = new QVBoxLayout(widget());
        layout->setContentsMargins(0, 0, 0, 0);
        m_settingsWidget = new OverviewSettingsWidget(widget());
        layout->addWidget(m_settingsWidget);

        connect(m_settingsWidget, &OverviewSettingsWidget::changed, this, [this]() {
            setNeedsSave(true);
            setRepresentsDefaults(m_settingsWidget->config() == OverviewConfig::OverviewConfig{});
        });
        connect(m_settingsWidget, &OverviewSettingsWidget::integrationRestored, this, [this]() {
            load();
        });
    }

    void load() override
    {
        auto cfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
        cfg->reparseConfiguration();
        const OverviewConfig::OverviewConfig loaded =
            OverviewConfig::loadOverviewConfig(cfg->group(QString::fromLatin1(PlasmaPlusBrand::kEffectConfigGroup)));
        m_settingsWidget->setConfig(loaded);
        m_settingsWidget->refreshIntegrationStatus();
        setNeedsSave(false);
        setRepresentsDefaults(loaded == OverviewConfig::OverviewConfig{});
    }

    void save() override
    {
        auto cfg = KSharedConfig::openConfig(QStringLiteral("kwinrc"));
        KConfigGroup group = cfg->group(QString::fromLatin1(PlasmaPlusBrand::kEffectConfigGroup));
        const OverviewConfig::OverviewConfig current = m_settingsWidget->config();
        OverviewConfig::saveOverviewConfig(group, current);
        cfg->sync();

        QDBusMessage reloadSig = QDBusMessage::createSignal(
            QStringLiteral("/PlasmaPlus"),
            QStringLiteral("org.plasmaplus.Config"),
            QStringLiteral("ReloadRequested"));
        QDBusConnection::sessionBus().send(reloadSig);

        QDBusMessage msg = QDBusMessage::createMethodCall(
            QStringLiteral("org.kde.KWin"),
            QStringLiteral("/Effects"),
            QStringLiteral("org.kde.kwin.Effects"),
            QStringLiteral("reconfigureEffect"));
        msg << QString::fromLatin1(PlasmaPlusBrand::kEffectId);
        QDBusConnection::sessionBus().asyncCall(msg);

        m_settingsWidget->refreshIntegrationStatus();
        setNeedsSave(false);
        setRepresentsDefaults(current == OverviewConfig::OverviewConfig{});
    }

    void defaults() override
    {
        const OverviewConfig::OverviewConfig def{};
        m_settingsWidget->setConfig(def);
        setNeedsSave(true);
        setRepresentsDefaults(true);
    }

private:
    OverviewSettingsWidget *m_settingsWidget = nullptr;
};

K_PLUGIN_CLASS_WITH_JSON(PlasmaPlusKcm, "kcm_plasmaplus.json")

#include "kcm_plasmaplus.moc"
