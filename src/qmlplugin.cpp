#include "brand.h"
#include "overviewcontroller.h"

#include <QQmlExtensionPlugin>
#include <qqml.h>

class PlasmaPlusQmlPlugin : public QQmlExtensionPlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)

public:
    void registerTypes(const char *uri) override
    {
        Q_ASSERT(QLatin1String(uri) == QLatin1String(PlasmaPlusBrand::kQmlModuleUri));
        qmlRegisterType<OverviewController>(uri, 1, 0, "OverviewController");
    }
};

#include "qmlplugin.moc"
