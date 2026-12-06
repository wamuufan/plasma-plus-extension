#include "brand.h"

#include <KCModule>
#include <KPluginFactory>
#include <QDialog>
#include <QEvent>
#include <QLabel>
#include <QPointer>
#include <QProcess>
#include <QPushButton>
#include <QTimer>
#include <QVBoxLayout>

class KWinPlasmaPlusConfig : public KCModule
{
    Q_OBJECT

public:
    explicit KWinPlasmaPlusConfig(QObject *parent, const KPluginMetaData &data)
        : KCModule(parent, data)
    {
        const QString displayName = QString::fromLatin1(PlasmaPlusBrand::kDisplayName);
        auto *layout = new QVBoxLayout(widget());
        auto *label = new QLabel(
            QStringLiteral("%1 settings live in System Settings → Window Management → %1.").arg(displayName),
            widget());
        label->setWordWrap(true);
        layout->addWidget(label);

        auto *openBtn = new QPushButton(QStringLiteral("Open %1 Settings").arg(displayName), widget());
        layout->addWidget(openBtn, 0, Qt::AlignLeft);
        layout->addStretch(1);

        connect(openBtn, &QPushButton::clicked, this, [this]() {
            launchSystemSettings();
        });

        widget()->installEventFilter(this);
        setNeedsSave(false);
    }

    void load() override
    {
        setNeedsSave(false);
    }

    void save() override
    {
        setNeedsSave(false);
    }

    void defaults() override
    {
        setNeedsSave(false);
    }

protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (watched == widget() && event->type() == QEvent::Show && !m_launchedOnce) {
            m_launchedOnce = true;
            if (launchSystemSettings()) {
                QPointer<QWidget> hostWidget(widget());
                QTimer::singleShot(0, widget(), [hostWidget]() {
                    if (!hostWidget) {
                        return;
                    }
                    if (auto *dlg = qobject_cast<QDialog *>(hostWidget->window())) {
                        dlg->close();
                    }
                });
            }
        }
        return KCModule::eventFilter(watched, event);
    }

private:
    bool launchSystemSettings() const
    {
        return QProcess::startDetached(
            QStringLiteral("systemsettings"),
            {QString::fromLatin1(PlasmaPlusBrand::kKcmId)});
    }

    bool m_launchedOnce = false;
};

K_PLUGIN_CLASS_WITH_JSON(KWinPlasmaPlusConfig, "kwin_plasmaplus_config.json")

#include "kwin_plasmaplus_config.moc"
