#!/usr/bin/env bash
set -euo pipefail

REQUIRE_OPENGL=0
EXTRACTED_INPUT=""

usage() {
    cat << 'EOF'
Usage: ./scripts/verify-kwin-runtime.sh [--require-opengl] <extracted-package-dir>

Run headless KWin Wayland (kwin_wayland --virtual) end-to-end runtime verification:
  1. Seed isolated HOME with test .desktop apps and stock KDE shortcut defaults
  2. Run install.sh --skip-deps into isolated HOME
  3. Boot kwin_wayland --virtual in isolated dbus-run-session
  4. Map a real Wayland client window
  5. Exercise kcm_plasmaplus.so Apply Recommended Setup & Restore Backed-Up KDE Defaults
  6. Verify live KGlobalAccel shortcut stealing, restoration, and round-trip re-apply
  7. Trigger Overview -> App Grid -> Close via live KGlobalAccel shortcuts and verify state
  8. Audit KWin logs for QML/OpenGL/plugin errors and verify uninstall.sh cleanup

Options:
  --require-opengl  Fail if KWin does not use OpenGL compositing
  -h, --help        Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --require-opengl)
            REQUIRE_OPENGL=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "Error: Unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
        *)
            if [[ -n "${EXTRACTED_INPUT}" ]]; then
                echo "Error: Unexpected extra argument '$1'" >&2
                usage >&2
                exit 1
            fi
            EXTRACTED_INPUT="$1"
            shift
            ;;
    esac
done

if [[ -z "${EXTRACTED_INPUT}" ]]; then
    usage >&2
    exit 1
fi

EXTRACTED_DIR="$(cd "${EXTRACTED_INPUT}" && pwd)"
if [[ ! -f "${EXTRACTED_DIR}/install.sh" || ! -d "${EXTRACTED_DIR}/PlasmaPlus-bin" ]]; then
    echo "Error: Invalid extracted package directory: ${EXTRACTED_DIR}" >&2
    exit 1
fi

if ! command -v kwin_wayland >/dev/null 2>&1; then
    echo "Error: kwin_wayland is not available in PATH." >&2
    exit 1
fi
if ! command -v dbus-run-session >/dev/null 2>&1; then
    echo "Error: dbus-run-session is not available in PATH." >&2
    exit 1
fi

TMP_RT="$(mktemp -d)"
FAKE_HOME="${TMP_RT}/home"
XDG_RUNTIME_DIR="${TMP_RT}/runtime"
KWIN_LOG="${TMP_RT}/kwin_wayland.log"
DRIVER_CPP="${TMP_RT}/runtime_driver.cpp"
DRIVER_BIN="${TMP_RT}/runtime_driver"

# D-Bus can start desktop services inside the test session that outlive it and keep writing to the
# terminal. Stop everything that still uses this run's private XDG_RUNTIME_DIR; the real session
# uses a different directory and is never matched.
stop_session_leftovers() {
    local sig="" env_file="" pid="" found=0
    for sig in TERM KILL; do
        found=0
        for env_file in /proc/[0-9]*/environ; do
            pid="${env_file#/proc/}"
            pid="${pid%/environ}"
            if [[ "${pid}" != "$$" ]] \
                && grep -zqxF -- "XDG_RUNTIME_DIR=${TMP_RT}/runtime" "${env_file}" 2>/dev/null; then
                kill -"${sig}" "${pid}" 2>/dev/null || true
                found=1
            fi
        done
        if [[ "${found}" -eq 0 ]]; then
            return 0
        fi
        sleep 0.5
    done
}

cleanup() {
    local pid_file=""
    local pid=""
    for pid_file in "${TMP_RT}/client.pid" "${TMP_RT}/kwin.pid"; do
        if [[ -f "${pid_file}" ]]; then
            pid="$(cat "${pid_file}" 2>/dev/null || true)"
            if [[ -n "${pid}" ]] && kill -0 "${pid}" 2>/dev/null; then
                kill "${pid}" 2>/dev/null || true
                sleep 0.2
                kill -9 "${pid}" 2>/dev/null || true
            fi
        fi
    done
    stop_session_leftovers
    if [[ -n "${TMP_RT:-}" && -d "${TMP_RT}" ]]; then
        rm -rf "${TMP_RT:?}"
    fi
}
trap cleanup EXIT

mkdir -p \
    "${FAKE_HOME}/.config" \
    "${FAKE_HOME}/.local/share/applications" \
    "${FAKE_HOME}/.cache" \
    "${XDG_RUNTIME_DIR}"
chmod 0700 "${XDG_RUNTIME_DIR}"

# Seed two valid desktop entries so AppListModel has real applications in bare containers
cat > "${FAKE_HOME}/.local/share/applications/plasmaplus-test-alpha.desktop" << 'EOF'
[Desktop Entry]
Type=Application
Name=PlasmaPlus Test Alpha
Comment=Runtime test application Alpha
Exec=/bin/true
Icon=utilities-terminal
Categories=Utility;
Terminal=false
EOF

cat > "${FAKE_HOME}/.local/share/applications/plasmaplus-test-beta.desktop" << 'EOF'
[Desktop Entry]
Type=Application
Name=PlasmaPlus Test Beta
Comment=Runtime test application Beta
Exec=/bin/true
Icon=system-file-manager
Categories=Utility;
Terminal=false
EOF

# Seed stock KDE shortcuts so conflict stealing and restoration are tested realistically
cat > "${FAKE_HOME}/.config/kglobalshortcutsrc" << 'EOF'
[kwin]
Overview=Meta+W,Meta+W,Toggle Overview

[plasmashell]
activate application launcher=Meta\tAlt+F1,Meta\tAlt+F1,Activate Application Launcher
next activity=Meta+A,none,Walk through activities
EOF

# A setting that is not ours: restoring must keep it
printf '[Windows]\nRollOverDesktops=true\n' > "${FAKE_HOME}/.config/kwinrc"

echo "Installing into isolated HOME (${FAKE_HOME})..."
HOME="${FAKE_HOME}" \
XDG_CONFIG_HOME="${FAKE_HOME}/.config" \
XDG_DATA_HOME="${FAKE_HOME}/.local/share" \
XDG_CACHE_HOME="${FAKE_HOME}/.cache" \
    "${EXTRACTED_DIR}/install.sh" --skip-deps

USER_QT_PLUGINS=""
for qt_cand in "${FAKE_HOME}/.local/lib64/qt6/plugins" "${FAKE_HOME}/.local/lib/qt6/plugins"; do
    if [[ -d "${qt_cand}" ]]; then
        USER_QT_PLUGINS="${qt_cand}"
        break
    fi
done
if [[ -z "${USER_QT_PLUGINS}" ]]; then
    echo "Error: User Qt6 plugin directory was not created in ${FAKE_HOME}." >&2
    exit 1
fi

USER_QT_QML=""
for qml_cand in "${FAKE_HOME}/.local/lib64/qt6/qml" "${FAKE_HOME}/.local/lib/qt6/qml"; do
    if [[ -d "${qml_cand}" ]]; then
        USER_QT_QML="${qml_cand}"
        break
    fi
done
if [[ -z "${USER_QT_QML}" ]]; then
    echo "Error: User Qt6 QML directory was not created in ${FAKE_HOME}." >&2
    exit 1
fi

KCM_SO_PATH="${USER_QT_PLUGINS}/plasma/kcms/systemsettings_qwidgets/kcm_plasmaplus.so"
if [[ ! -f "${KCM_SO_PATH}" ]]; then
    echo "Error: Installed KCM plugin not found: ${KCM_SO_PATH}" >&2
    exit 1
fi

# Discover Qt6 / KF6 libraries and headers (mirrors build.sh / verify-package.sh)
SYS_LIBDIR=""
for lib_cand in "/usr/lib64" "/usr/lib/x86_64-linux-gnu" "/usr/lib"; do
    if [[ -e "${lib_cand}/libQt6Core.so.6" && -e "${lib_cand}/libKF6KCMUtils.so.6" ]]; then
        SYS_LIBDIR="${lib_cand}"
        break
    fi
done
if [[ -z "${SYS_LIBDIR}" ]]; then
    echo "Error: Could not locate Qt6/KF6KCMUtils shared libraries for runtime driver." >&2
    exit 1
fi

INC_PREFIX=""
for pfx in "" "${HOME}/.cache/plasma-plus-extension/sysroot"; do
    if [[ -d "${pfx}/usr/include/KF6/KCoreAddons" && -d "${pfx}/usr/include/KF6/KCMUtils" ]]; then
        INC_PREFIX="${pfx}"
        break
    fi
done
if [[ ! -d "${INC_PREFIX}/usr/include/KF6/KCMUtils" ]]; then
    echo "Error: Could not locate KF6 KCMUtils header directory for runtime driver." >&2
    exit 1
fi

QT_INC_BASE=""
for inc_cand in "${INC_PREFIX}/usr/include/qt6" "${INC_PREFIX}/usr/include/x86_64-linux-gnu/qt6"; do
    if [[ -d "${inc_cand}/QtCore" ]]; then
        QT_INC_BASE="${inc_cand}"
        break
    fi
done
if [[ -z "${QT_INC_BASE}" && -z "${INC_PREFIX}" ]]; then
    if command -v qtpaths6 >/dev/null 2>&1; then
        QT_INC_BASE="$(qtpaths6 --query QT_INSTALL_HEADERS 2>/dev/null || true)"
    elif command -v qtpaths >/dev/null 2>&1; then
        QT_INC_BASE="$(qtpaths --query QT_INSTALL_HEADERS 2>/dev/null || true)"
    fi
fi
if [[ -z "${QT_INC_BASE}" || ! -d "${QT_INC_BASE}" ]]; then
    echo "Error: Could not locate Qt6 header directory for runtime driver." >&2
    exit 1
fi

cat > "${DRIVER_CPP}" << 'EOF'
#include "overviewconfig.h"

#include <KCModule>
#include <KPluginFactory>
#include <KPluginMetaData>
#include <QApplication>
#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QDBusVariant>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QJsonObject>
#include <QKeySequence>
#include <QLabel>
#include <QPluginLoader>
#include <QPushButton>
#include <QRegularExpression>
#include <QStringList>
#include <QThread>
#include <QTimer>
#include <QWidget>

#include <array>
#include <cstdlib>
#include <iostream>
#include <memory>

struct KdeKeySequence {
    std::array<int, 4> keys{0, 0, 0, 0};
};
Q_DECLARE_METATYPE(KdeKeySequence)
Q_DECLARE_METATYPE(QList<KdeKeySequence>)

inline QDBusArgument &operator<<(QDBusArgument &arg, const KdeKeySequence &seq)
{
    arg.beginStructure();
    arg.beginArray(QMetaType::Int);
    for (int i = 0; i < 4; ++i) {
        arg << seq.keys[i];
    }
    arg.endArray();
    arg.endStructure();
    return arg;
}

inline const QDBusArgument &operator>>(const QDBusArgument &arg, KdeKeySequence &seq)
{
    seq.keys = {0, 0, 0, 0};
    arg.beginStructure();
    arg.beginArray();
    int idx = 0;
    while (!arg.atEnd()) {
        int val = 0;
        arg >> val;
        if (idx < 4) {
            seq.keys[idx++] = val;
        }
    }
    arg.endArray();
    arg.endStructure();
    return arg;
}

static void registerDBusTypes()
{
    static const bool registered = []() {
        qDBusRegisterMetaType<KdeKeySequence>();
        qDBusRegisterMetaType<QList<KdeKeySequence>>();
        return true;
    }();
    Q_UNUSED(registered);
}

static void installWatchdog(int timeoutMs, const char *label)
{
    QTimer::singleShot(timeoutMs, [label]() {
        std::cerr << "Error: Watchdog timeout (" << label << ")\n";
        std::exit(1);
    });
}

static void processEventsForMs(int ms)
{
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
}

static std::unique_ptr<KCModule> loadKcmModule(const QString &soPath)
{
    QPluginLoader loader(soPath);
    QObject *inst = loader.instance();
    if (!inst) {
        std::cerr << "Error: QPluginLoader::instance() failed for " << soPath.toStdString()
                  << ": " << loader.errorString().toStdString() << "\n";
        return nullptr;
    }
    auto *factory = qobject_cast<KPluginFactory *>(inst);
    if (!factory) {
        std::cerr << "Error: Loaded plugin is not a KPluginFactory: " << soPath.toStdString() << "\n";
        return nullptr;
    }
    const QJsonObject metaJson = loader.metaData().value(QStringLiteral("MetaData")).toObject();
    const KPluginMetaData meta(metaJson, soPath);
    factory->setMetaData(meta);
    std::unique_ptr<KCModule> kcm(factory->create<KCModule>(nullptr));
    if (!kcm) {
        std::cerr << "Error: KPluginFactory::create<KCModule>() returned null for "
                  << soPath.toStdString() << "\n";
        return nullptr;
    }
    return kcm;
}

static QList<QKeySequence> queryShortcutKeys(const QStringList &actionId, bool *ok)
{
    registerDBusTypes();
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/kglobalaccel"),
        QStringLiteral("org.kde.KGlobalAccel"),
        QStringLiteral("shortcutKeys"));
    msg << actionId;
    QDBusMessage rawReply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
    if (rawReply.type() != QDBusMessage::ReplyMessage) {
        if (ok) {
            *ok = false;
        }
        std::cerr << "Error: shortcutKeys D-Bus call failed for "
                  << actionId.join(QLatin1Char('/')).toStdString() << ": "
                  << rawReply.errorName().toStdString() << " - "
                  << rawReply.errorMessage().toStdString() << "\n";
        return {};
    }
    QDBusReply<QList<KdeKeySequence>> reply(rawReply);
    if (!reply.isValid()) {
        if (ok) {
            *ok = false;
        }
        std::cerr << "Error: shortcutKeys reply decode failed: "
                  << reply.error().message().toStdString() << "\n";
        return {};
    }
    if (ok) {
        *ok = true;
    }
    QList<QKeySequence> out;
    const QList<KdeKeySequence> rawList = reply.value();
    for (const KdeKeySequence &seq : rawList) {
        const QKeySequence ks(seq.keys[0], seq.keys[1], seq.keys[2], seq.keys[3]);
        if (!ks.isEmpty()) {
            out.append(ks);
        }
    }
    return out;
}

static bool containsKey(const QList<QKeySequence> &list, const QKeySequence &target)
{
    for (const QKeySequence &ks : list) {
        if (ks == target) {
            return true;
        }
    }
    return false;
}

static QString formatKeyList(const QList<QKeySequence> &list)
{
    QStringList parts;
    for (const QKeySequence &ks : list) {
        parts.append(ks.toString(QKeySequence::PortableText));
    }
    return parts.isEmpty() ? QStringLiteral("<empty>") : parts.join(QStringLiteral(", "));
}

static QString queryKWinSupportInformation();

static int runWaitReady(int timeoutMs)
{
    QElapsedTimer timer;
    timer.start();
    auto bus = QDBusConnection::sessionBus();
    while (timer.elapsed() < timeoutMs) {
        auto *iface = bus.interface();
        if (iface
            && iface->isServiceRegistered(QStringLiteral("org.kde.KWin"))
            && iface->isServiceRegistered(QStringLiteral("org.kde.kglobalaccel"))) {
            if (!queryKWinSupportInformation().isEmpty()) {
                return 0;
            }
        }
        QThread::msleep(150);
    }
    std::cerr << "Error: Timed out waiting for org.kde.KWin and org.kde.kglobalaccel on D-Bus.\n";
    return 1;
}

static int runClientWindow(int argc, char **argv)
{
    QApplication app(argc, argv);
    QWidget win;
    win.setWindowTitle(QStringLiteral("PlasmaPlus Runtime Test Window"));
    win.resize(480, 320);
    win.show();
    return app.exec();
}

static int runKcmAction(int argc, char **argv, const QString &soPath, bool applyMode)
{
    QApplication app(argc, argv);
    installWatchdog(25000, applyMode ? "kcm-apply" : "kcm-restore");

    std::unique_ptr<KCModule> kcm = loadKcmModule(soPath);
    if (!kcm) {
        return 1;
    }
    kcm->load();
    processEventsForMs(100);

    const QString btnName = applyMode
        ? QStringLiteral("applyQuickSetupButton")
        : QStringLiteral("restoreStockDefaultsButton");
    // The settings page must offer every option of the schema, exactly once
    QStringList shown;
    const auto widgets = kcm->widget()->findChildren<QWidget *>();
    for (const QWidget *widget : widgets) {
        if (widget->property("optionKeys").isValid()) {
            shown = widget->property("optionKeys").toStringList();
        }
    }
    QStringList expected;
    for (const auto &f : OverviewConfig::kIntFields) {
        expected.append(QString::fromLatin1(f.key));
    }
    for (const auto &f : OverviewConfig::kEdgeFields) {
        expected.append(QString::fromLatin1(f.key));
    }
    for (const auto &f : OverviewConfig::kDoubleFields) {
        expected.append(QString::fromLatin1(f.key));
    }
    for (const auto &f : OverviewConfig::kBoolFields) {
        expected.append(QString::fromLatin1(f.key));
    }
    shown.sort();
    expected.sort();
    if (shown != expected) {
        for (const QString &key : std::as_const(expected)) {
            if (shown.count(key) != 1) {
                std::cerr << "Error: option " << key.toStdString() << " appears " << shown.count(key) << " times in the settings page.\n";
            }
        }
        return 1;
    }

    auto *btn = kcm->widget()->findChild<QPushButton *>(btnName);
    if (!btn) {
        std::cerr << "Error: Button not found: " << btnName.toStdString() << "\n";
        return 1;
    }
    btn->click();
    processEventsForMs(600);

    auto *lbl = kcm->widget()->findChild<QLabel *>(QStringLiteral("integrationStatusLabel"));
    if (!lbl) {
        std::cerr << "Error: Label not found: integrationStatusLabel\n";
        return 1;
    }
    const QString status = lbl->property("status").toString();
    std::cout << "KCM status (" << (applyMode ? "apply" : "restore") << "): "
              << status.toStdString() << "\n";

    if (applyMode) {
        const bool ok = status.contains(QStringLiteral("Effect enabled: Yes"))
            && status.contains(QStringLiteral("Conflicting effects disabled: Yes"))
            && status.contains(QStringLiteral("Standalone Meta bound: Yes"))
            && status.contains(QStringLiteral("Backup: Ready"));
        if (!ok) {
            std::cerr << "Error: KCM apply status check failed.\n";
            return 1;
        }
    } else {
        if (!status.contains(QStringLiteral("Standalone Meta bound: No"))) {
            std::cerr << "Error: KCM restore status check failed.\n";
            return 1;
        }
        if (!status.contains(QStringLiteral("Effect enabled: No"))) {
            std::cerr << "Error: KCM restore left the effect enabled.\n";
            return 1;
        }
    }
    return 0;
}

static int runVerifyShortcuts(const QString &mode)
{
    const QKeySequence metaKey(Qt::Key_Meta);
    const QKeySequence metaWKey(Qt::META | Qt::Key_W);
    const QKeySequence metaAKey(Qt::META | Qt::Key_A);
    const QKeySequence altF1Key(Qt::ALT | Qt::Key_F1);

    bool okToggle = false;
    bool okApps = false;
    bool okLauncher = false;
    const QList<QKeySequence> toggleKeys = queryShortcutKeys(
        {QStringLiteral("kwin"), QStringLiteral("PlasmaPlusToggle"), QStringLiteral("KWin"), QString()},
        &okToggle);
    const QList<QKeySequence> appsKeys = queryShortcutKeys(
        {QStringLiteral("kwin"), QStringLiteral("PlasmaPlusApps"), QStringLiteral("KWin"), QString()},
        &okApps);
    const QList<QKeySequence> launcherKeys = queryShortcutKeys(
        {QStringLiteral("plasmashell"), QStringLiteral("activate application launcher"), QStringLiteral("plasmashell"), QString()},
        &okLauncher);

    if (!okToggle || !okApps || !okLauncher) {
        return 1;
    }

    std::cout << "Shortcuts [" << mode.toStdString() << "]:"
              << " PlasmaPlusToggle=[" << formatKeyList(toggleKeys).toStdString() << "]"
              << " PlasmaPlusApps=[" << formatKeyList(appsKeys).toStdString() << "]"
              << " Launcher=[" << formatKeyList(launcherKeys).toStdString() << "]\n";

    if (mode == QLatin1String("applied")) {
        if (!containsKey(toggleKeys, metaKey) || !containsKey(toggleKeys, metaWKey)) {
            std::cerr << "Error: PlasmaPlusToggle missing Meta or Meta+W.\n";
            return 1;
        }
        if (!containsKey(appsKeys, metaAKey)) {
            std::cerr << "Error: PlasmaPlusApps missing Meta+A.\n";
            return 1;
        }
        if (containsKey(launcherKeys, metaKey)) {
            std::cerr << "Error: plasmashell launcher still holds standalone Meta.\n";
            return 1;
        }
        if (!containsKey(launcherKeys, altF1Key)) {
            std::cerr << "Error: plasmashell launcher lost secondary Alt+F1 binding.\n";
            return 1;
        }
        return 0;
    }

    if (mode == QLatin1String("restored")) {
        if (!toggleKeys.isEmpty()) {
            std::cerr << "Error: PlasmaPlusToggle not cleared on restore.\n";
            return 1;
        }
        if (!appsKeys.isEmpty()) {
            std::cerr << "Error: PlasmaPlusApps not cleared on restore.\n";
            return 1;
        }
        if (!containsKey(launcherKeys, metaKey)) {
            std::cerr << "Error: plasmashell launcher did not regain Meta on restore.\n";
            return 1;
        }
        return 0;
    }

    std::cerr << "Error: Unknown verify-shortcuts mode: " << mode.toStdString() << "\n";
    return 1;
}

static bool queryLoadedEffects(QStringList *outEffects)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/Effects"),
        QStringLiteral("org.freedesktop.DBus.Properties"),
        QStringLiteral("Get"));
    msg << QStringLiteral("org.kde.kwin.Effects") << QStringLiteral("loadedEffects");
    QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return false;
    }
    const QDBusVariant var = reply.arguments().at(0).value<QDBusVariant>();
    *outEffects = var.variant().toStringList();
    return true;
}

static bool invokeKWinShortcut(const QString &shortcutName)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.kglobalaccel"),
        QStringLiteral("/component/kwin"),
        QStringLiteral("org.kde.kglobalaccel.Component"),
        QStringLiteral("invokeShortcut"));
    msg << shortcutName;
    QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
    if (reply.type() != QDBusMessage::ReplyMessage) {
        std::cerr << "Error: invokeShortcut(" << shortcutName.toStdString() << ") failed: "
                  << reply.errorMessage().toStdString() << "\n";
        return false;
    }
    return true;
}

static QString queryKWinSupportInformation()
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("/KWin"),
        QStringLiteral("org.kde.KWin"),
        QStringLiteral("supportInformation"));
    QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 5000);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return {};
    }
    return reply.arguments().at(0).toString();
}

static int runCompositorType()
{
    const QString info = queryKWinSupportInformation();
    if (info.isEmpty()) {
        std::cerr << "Error: Failed to query org.kde.KWin.supportInformation.\n";
        return 1;
    }
    if (info.contains(QStringLiteral("Compositing is not active"))) {
        std::cout << "Compositing Type: none (Compositing is not active)\n";
        return 0;
    }
    const QRegularExpression re(QStringLiteral("(?:^|\\n)\\s*Compositing Type:\\s*([^\\n]+)"));
    const QRegularExpressionMatch m = re.match(info);
    const QString compType = m.hasMatch() ? m.captured(1).trimmed() : QStringLiteral("unknown");
    std::cout << "Compositing Type: " << compType.toStdString() << "\n";
    return 0;
}

static QString queryPlasmaPlusSupportSection()
{
    const QString info = queryKWinSupportInformation();
    if (info.isEmpty()) {
        return {};
    }
    const int idx = info.indexOf(QStringLiteral("\nplasmaplus:\n"));
    if (idx < 0) {
        return {};
    }
    const int start = idx + 1;
    int end = info.indexOf(QStringLiteral("\n\n"), start);
    if (end < 0) {
        end = info.size();
    }
    return info.mid(start, end - start);
}

static bool sectionHasProp(const QString &section, const QString &key, const QString &valRegex)
{
    const QRegularExpression re(
        QStringLiteral("(?:^|\\n)\\s*")
        + QRegularExpression::escape(key)
        + QStringLiteral(":\\s*")
        + valRegex
        + QStringLiteral("(?:\\n|$)"));
    return re.match(section).hasMatch();
}

static bool waitForSupportState(const QString &label,
                                const QString &key, const QString &val,
                                int timeoutMs)
{
    QElapsedTimer timer;
    timer.start();
    QString lastSection;
    while (timer.elapsed() < timeoutMs) {
        lastSection = queryPlasmaPlusSupportSection();
        if (!lastSection.isEmpty()
            && sectionHasProp(lastSection, key, val)) {
            std::cout << "[OK] " << label.toStdString() << " verified ("
                      << key.toStdString() << "=" << val.toStdString() << ")\n";
            return true;
        }
        QThread::msleep(100);
    }
    std::cerr << "Error: Timed out waiting for " << label.toStdString() << ".\n";
    std::cerr << "Last plasmaplus supportInformation section:\n"
              << (lastSection.isEmpty() ? "<missing>" : lastSection.toStdString()) << "\n";
    return false;
}

static int runTriggerAndVerify()
{
    QElapsedTimer loadTimer;
    loadTimer.start();
    bool loaded = false;
    QStringList effects;
    while (loadTimer.elapsed() < 10000) {
        if (queryLoadedEffects(&effects) && effects.contains(QStringLiteral("plasmaplus"))) {
            loaded = true;
            break;
        }
        QThread::msleep(150);
    }
    if (!loaded) {
        std::cerr << "Error: plasmaplus effect was not loaded in KWin within 10s. Loaded: "
                  << effects.join(QStringLiteral(", ")).toStdString() << "\n";
        return 1;
    }
    std::cout << "[OK] plasmaplus loaded in KWin.\n";

    if (!invokeKWinShortcut(QStringLiteral("PlasmaPlusToggle"))) {
        return 1;
    }
    if (!waitForSupportState(QStringLiteral("Overview open"),
                             QStringLiteral("visible"), QStringLiteral("true"),
                             5000)) {
        return 1;
    }

    if (!invokeKWinShortcut(QStringLiteral("PlasmaPlusApps"))) {
        return 1;
    }
    if (!waitForSupportState(QStringLiteral("App Grid active"),
                             QStringLiteral("visible"), QStringLiteral("true"),
                             5000)) {
        return 1;
    }

    if (!invokeKWinShortcut(QStringLiteral("PlasmaPlusToggle"))) {
        return 1;
    }
    if (!waitForSupportState(QStringLiteral("Overview/App Grid close"),
                             QStringLiteral("visible"), QStringLiteral("false"),
                             5000)) {
        return 1;
    }

    // Allow OverviewController shutdown timer (~325ms) to settle cleanly
    QThread::msleep(450);

    if (!invokeKWinShortcut(QStringLiteral("PlasmaPlusApps"))) {
        return 1;
    }
    if (!waitForSupportState(QStringLiteral("Direct App Grid open"),
                             QStringLiteral("visible"), QStringLiteral("true"),
                             5000)) {
        return 1;
    }

    if (!invokeKWinShortcut(QStringLiteral("PlasmaPlusToggle"))) {
        return 1;
    }
    if (!waitForSupportState(QStringLiteral("Direct App Grid close"),
                             QStringLiteral("visible"), QStringLiteral("false"),
                             5000)) {
        return 1;
    }

    QThread::msleep(450);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 2) {
        std::cerr << "Usage: runtime_driver <subcommand> [args...]\n";
        return 1;
    }
    const QString cmd = QString::fromLocal8Bit(argv[1]);
    if (cmd == QLatin1String("client-window")) {
        return runClientWindow(argc, argv);
    }
    if (cmd == QLatin1String("kcm-apply")) {
        if (argc < 3) {
            std::cerr << "Usage: runtime_driver kcm-apply <kcm_plasmaplus.so>\n";
            return 1;
        }
        return runKcmAction(argc, argv, QString::fromLocal8Bit(argv[2]), true);
    }
    if (cmd == QLatin1String("kcm-restore")) {
        if (argc < 3) {
            std::cerr << "Usage: runtime_driver kcm-restore <kcm_plasmaplus.so>\n";
            return 1;
        }
        return runKcmAction(argc, argv, QString::fromLocal8Bit(argv[2]), false);
    }

    QCoreApplication app(argc, argv);
    installWatchdog(30000, argv[1]);

    if (cmd == QLatin1String("wait-ready")) {
        const int ms = (argc >= 3) ? QString::fromLocal8Bit(argv[2]).toInt() : 15000;
        return runWaitReady(ms > 0 ? ms : 15000);
    }
    if (cmd == QLatin1String("compositor-type")) {
        return runCompositorType();
    }
    if (cmd == QLatin1String("verify-shortcuts")) {
        if (argc < 3) {
            std::cerr << "Usage: runtime_driver verify-shortcuts <applied|restored>\n";
            return 1;
        }
        return runVerifyShortcuts(QString::fromLocal8Bit(argv[2]));
    }
    if (cmd == QLatin1String("trigger-and-verify")) {
        return runTriggerAndVerify();
    }

    std::cerr << "Error: Unknown subcommand: " << cmd.toStdString() << "\n";
    return 1;
}
EOF

DRIVER_INC=(
    -I"$(cd "$(dirname "${BASH_SOURCE[0]}")/../src" && pwd)"
    -I"${INC_PREFIX}/usr/include/KF6/KConfig"
    -I"${INC_PREFIX}/usr/include/KF6/KConfigCore"
    -I"${QT_INC_BASE}"
    -I"${QT_INC_BASE}/QtCore"
    -I"${QT_INC_BASE}/QtGui"
    -I"${QT_INC_BASE}/QtWidgets"
    -I"${QT_INC_BASE}/QtDBus"
    -I"${INC_PREFIX}/usr/include/KF6/KCoreAddons"
    -I"${INC_PREFIX}/usr/include/KF6/KCMUtils"
)
if [[ -d "${INC_PREFIX}/usr/include/KF6" ]]; then
    DRIVER_INC+=(-I"${INC_PREFIX}/usr/include/KF6")
fi
if [[ -d "${INC_PREFIX}/usr/include/KF6/KCMUtilsCore" ]]; then
    DRIVER_INC+=(-I"${INC_PREFIX}/usr/include/KF6/KCMUtilsCore")
fi

DRIVER_LIBS=(
    "${SYS_LIBDIR}/libKF6KCMUtils.so.6"
)
if [[ -e "${SYS_LIBDIR}/libKF6KCMUtilsCore.so.6" ]]; then
    DRIVER_LIBS+=("${SYS_LIBDIR}/libKF6KCMUtilsCore.so.6")
fi
DRIVER_LIBS+=(
    "${SYS_LIBDIR}/libKF6ConfigCore.so.6"
    "${SYS_LIBDIR}/libKF6CoreAddons.so.6"
    "${SYS_LIBDIR}/libQt6DBus.so.6"
    "${SYS_LIBDIR}/libQt6Widgets.so.6"
    "${SYS_LIBDIR}/libQt6Gui.so.6"
    "${SYS_LIBDIR}/libQt6Core.so.6"
)

echo "Compiling runtime test driver..."
g++ -std=c++20 -O2 -fPIC \
    "${DRIVER_INC[@]}" \
    "${DRIVER_CPP}" \
    "${DRIVER_LIBS[@]}" \
    -o "${DRIVER_BIN}"

PLASMA_ENV_SH="${FAKE_HOME}/.config/plasma-workspace/env/90-plasmaplus-plugins.sh"
if [[ ! -f "${PLASMA_ENV_SH}" ]]; then
    echo "Error: Missing plasma-workspace/env script: ${PLASMA_ENV_SH}" >&2
    exit 1
fi

# Copy kwin_wayland into TMP_RT to strip security.capability xattrs portably across containers
KWIN_BIN_ORIG="$(command -v kwin_wayland)"
KWIN_BIN_RUN="${TMP_RT}/kwin_wayland"
install -m 0755 "${KWIN_BIN_ORIG}" "${KWIN_BIN_RUN}"

echo "Starting headless kwin_wayland --virtual in isolated D-Bus session..."
(
export TMP_RT FAKE_HOME XDG_RUNTIME_DIR KWIN_LOG DRIVER_BIN KCM_SO_PATH KWIN_BIN_RUN REQUIRE_OPENGL
export XDG_CONFIG_HOME="${FAKE_HOME}/.config"
export XDG_DATA_HOME="${FAKE_HOME}/.local/share"
export XDG_CACHE_HOME="${FAKE_HOME}/.cache"
export HOME="${FAKE_HOME}"
unset QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH
# shellcheck source=/dev/null
. "${PLASMA_ENV_SH}"
export LIBGL_ALWAYS_SOFTWARE=1

dbus-run-session -- bash -c '
    set -euo pipefail
    unset WAYLAND_DISPLAY DISPLAY KWIN_DRM_DEVICES QT_QPA_PLATFORM

    CLIENT_PID=""
    KWIN_PID=""
    inner_cleanup() {
        if [[ -n "${CLIENT_PID}" ]] && kill -0 "${CLIENT_PID}" 2>/dev/null; then
            kill "${CLIENT_PID}" 2>/dev/null || true
            wait "${CLIENT_PID}" 2>/dev/null || true
        fi
        if [[ -n "${KWIN_PID}" ]] && kill -0 "${KWIN_PID}" 2>/dev/null; then
            kill "${KWIN_PID}" 2>/dev/null || true
            for _ in $(seq 1 20); do
                if ! kill -0 "${KWIN_PID}" 2>/dev/null; then
                    break
                fi
                sleep 0.1
            done
            if kill -0 "${KWIN_PID}" 2>/dev/null; then
                kill -9 "${KWIN_PID}" 2>/dev/null || true
            fi
            wait "${KWIN_PID}" 2>/dev/null || true
        fi
    }
    trap inner_cleanup EXIT

    "${KWIN_BIN_RUN}" --virtual --no-lockscreen --no-kactivities --width 1280 --height 800 -s kwin-plasmaplus-test >"${KWIN_LOG}" 2>&1 &
    KWIN_PID=$!
    printf "%s" "${KWIN_PID}" > "${TMP_RT}/kwin.pid"

    ready=0
    for _ in $(seq 1 100); do
        if ! kill -0 "${KWIN_PID}" 2>/dev/null; then
            echo "Error: kwin_wayland exited prematurely." >&2
            cat "${KWIN_LOG}" >&2
            exit 1
        fi
        if [[ -S "${XDG_RUNTIME_DIR}/kwin-plasmaplus-test" ]]; then
            ready=1
            break
        fi
        sleep 0.15
    done
    if [[ "${ready}" -ne 1 ]]; then
        echo "Error: Timed out waiting for Wayland socket ${XDG_RUNTIME_DIR}/kwin-plasmaplus-test." >&2
        cat "${KWIN_LOG}" >&2
        exit 1
    fi

    if ! "${DRIVER_BIN}" wait-ready 15000; then
        cat "${KWIN_LOG}" >&2
        exit 1
    fi

    QT_QPA_PLATFORM=wayland WAYLAND_DISPLAY=kwin-plasmaplus-test "${DRIVER_BIN}" client-window >/dev/null 2>&1 &
    CLIENT_PID=$!
    printf "%s" "${CLIENT_PID}" > "${TMP_RT}/client.pid"
    sleep 0.4
    if ! kill -0 "${CLIENT_PID}" 2>/dev/null; then
        echo "Error: Dummy Wayland client window failed to stay alive." >&2
        cat "${KWIN_LOG}" >&2
        exit 1
    fi

    COMP_TYPE="$("${DRIVER_BIN}" compositor-type)"
    echo "${COMP_TYPE}"

    if [[ "${COMP_TYPE}" == "Compositing Type: OpenGL"* ]]; then
        echo "--- Step 1: KCM Apply Recommended Setup ---"
        QT_QPA_PLATFORM=offscreen "${DRIVER_BIN}" kcm-apply "${KCM_SO_PATH}"
        "${DRIVER_BIN}" verify-shortcuts applied

        echo "--- Step 2: Live Shortcut Transitions (Overview -> App Grid -> Close) ---"
        if ! "${DRIVER_BIN}" trigger-and-verify; then
            cat "${KWIN_LOG}" >&2
            exit 1
        fi

        echo "--- Step 3: KCM Restore Backed-Up KDE Defaults ---"
        QT_QPA_PLATFORM=offscreen "${DRIVER_BIN}" kcm-restore "${KCM_SO_PATH}"
        "${DRIVER_BIN}" verify-shortcuts restored

        echo "--- Step 4: KCM Re-Apply Round-Trip ---"
        QT_QPA_PLATFORM=offscreen "${DRIVER_BIN}" kcm-apply "${KCM_SO_PATH}"
        "${DRIVER_BIN}" verify-shortcuts applied
        if ! "${DRIVER_BIN}" trigger-and-verify; then
            cat "${KWIN_LOG}" >&2
            exit 1
        fi
    else
        if [[ "${REQUIRE_OPENGL}" -eq 1 ]]; then
            echo "Error: --require-opengl specified, but KWin is not using OpenGL compositing (${COMP_TYPE})." >&2
            cat "${KWIN_LOG}" >&2
            exit 1
        fi
        echo "[INFO] KWin is using QPainter compositing on GPU-less runner; verifying KWin startup, KGlobalAccel shortcut stealing/restoration, KCM backup/restore, and log cleanliness"

        echo "--- Step 1 (QPainter fallback): KCM Apply Recommended Setup ---"
        QT_QPA_PLATFORM=offscreen "${DRIVER_BIN}" kcm-apply "${KCM_SO_PATH}"
        "${DRIVER_BIN}" verify-shortcuts applied

        echo "--- Step 2 (QPainter fallback): KCM Restore Backed-Up KDE Defaults ---"
        QT_QPA_PLATFORM=offscreen "${DRIVER_BIN}" kcm-restore "${KCM_SO_PATH}"
        "${DRIVER_BIN}" verify-shortcuts restored
    fi

    inner_cleanup
    KWIN_PID=""
    CLIENT_PID=""
    rm -f "${TMP_RT}/client.pid" "${TMP_RT}/kwin.pid"
'
)

echo "Auditing KWin compositor log for QML/plugin errors..."
FATAL_PATTERN='Failed to load|is not available|TypeError:|ReferenceError:|SyntaxError:|Cannot assign to non-existent property|Repeater:|non-Item parent|symbol lookup error|Segmentation fault'
FILTERED_LOG="$(grep -vE 'kwin_core: Failed to load cursor theme|Failed to load overview:.*org\.kde\.milou' "${KWIN_LOG}" || true)"
if printf '%s\n' "${FILTERED_LOG}" | grep -qE "${FATAL_PATTERN}"; then
    echo "Error: Fatal QML/plugin/runtime errors found in kwin_wayland log:" >&2
    printf '%s\n' "${FILTERED_LOG}" | grep -nE "${FATAL_PATTERN}" >&2
    echo "--- Full kwin_wayland.log ---" >&2
    cat "${KWIN_LOG}" >&2
    exit 1
fi
echo "[OK] No fatal QML/plugin/OpenGL errors in kwin_wayland log."

if ! grep -qxF "RollOverDesktops=true" "${FAKE_HOME}/.config/kwinrc"; then
    echo "Error: Unrelated kwinrc settings were lost during apply/restore." >&2
    exit 1
fi

echo "Verifying uninstall.sh cleanup from runtime test HOME..."
HOME="${FAKE_HOME}" "${FAKE_HOME}/.local/bin/PlasmaPlus/uninstall.sh" <<< $'y\ny\n'

MUST_BE_REMOVED=(
    "${USER_QT_QML}/org/plasmaplus"
    "${USER_QT_PLUGINS}/plasma/kcms/systemsettings_qwidgets/kcm_plasmaplus.so"
    "${USER_QT_PLUGINS}/kwin/effects/configs/kwin_plasmaplus_config.so"
    "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus"
    "${FAKE_HOME}/.local/share/plasma/plasmoids/org.plasmaplus.apps"
    "${FAKE_HOME}/.config/environment.d/90-plasmaplus-plugins.conf"
    "${FAKE_HOME}/.config/plasma-workspace/env/90-plasmaplus-plugins.sh"
    "${FAKE_HOME}/.local/bin/plasmaplus-settings"
    "${FAKE_HOME}/.local/bin/PlasmaPlus"
)
for rem_path in "${MUST_BE_REMOVED[@]}"; do
    if [[ -e "${rem_path}" || -L "${rem_path}" ]]; then
        echo "Error: Path was not removed by uninstall.sh: ${rem_path}" >&2
        exit 1
    fi
done

echo "[SUCCESS] Headless KWin Wayland E2E runtime verification passed."
