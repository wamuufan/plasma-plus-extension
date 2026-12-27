#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REQUIRE_RUNTIME=0
REQUIRE_OPENGL=0
ARCHIVE_INPUT=""

usage() {
    cat << 'EOF'
Usage: ./scripts/verify-package.sh [--require-runtime] [--require-opengl] <path-to-archive.tar.gz>

Verify a built Plasma Plus Extension release archive:
  A. SHA-256 checksum verification
  B. Archive extraction, required files, and BUILD_INFO.env check
  C. ELF & cross-distro Qt ABI portability audit (ldd, readelf, nm)
  D. Runtime dlopen(RTLD_NOW) + QPluginLoader + KPluginFactory + QQmlComponent smoke test
  E. QML static lint (qmllint)
  F. Isolated HOME install.sh + backup restore + uninstall.sh round-trip
  G. Headless KWin Wayland E2E runtime verification (verify-kwin-runtime.sh)

Options:
  --require-runtime  Fail if kwin_wayland or dbus-run-session is missing instead of warning
  --require-opengl   Fail if KWin does not use OpenGL compositing during runtime verification
  -h, --help         Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --require-runtime)
            REQUIRE_RUNTIME=1
            shift
            ;;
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
            if [[ -n "${ARCHIVE_INPUT}" ]]; then
                echo "Error: Unexpected extra argument '$1'" >&2
                usage >&2
                exit 1
            fi
            ARCHIVE_INPUT="$1"
            shift
            ;;
    esac
done

if [[ -z "${ARCHIVE_INPUT}" ]]; then
    usage >&2
    exit 1
fi
if [[ ! -f "${ARCHIVE_INPUT}" ]]; then
    echo "Error: Archive not found: ${ARCHIVE_INPUT}" >&2
    exit 1
fi

ARCHIVE_DIR="$(cd "$(dirname "${ARCHIVE_INPUT}")" && pwd)"
ARCHIVE_FILE="$(basename "${ARCHIVE_INPUT}")"
ARCHIVE_ABS="${ARCHIVE_DIR}/${ARCHIVE_FILE}"
SHA_FILE="${ARCHIVE_ABS}.sha256"

if [[ ! -f "${SHA_FILE}" ]]; then
    echo "Error: Checksum file not found: ${SHA_FILE}" >&2
    exit 1
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
    rm -rf "${TMP_DIR:?}"
}
trap cleanup EXIT

echo "=== [Step A] Verifying SHA-256 checksum ==="
(
    cd "${ARCHIVE_DIR}"
    sha256sum -c "$(basename "${SHA_FILE}")"
)

echo "=== [Step B] Extracting archive and checking required files ==="
EXTRACT_ROOT="${TMP_DIR}/extract"
mkdir -p "${EXTRACT_ROOT}"
tar -xzf "${ARCHIVE_ABS}" -C "${EXTRACT_ROOT}"

ARCHIVE_BASE="${ARCHIVE_FILE%.tar.gz}"
EXTRACTED_DIR="${EXTRACT_ROOT}/${ARCHIVE_BASE}"
if [[ ! -d "${EXTRACTED_DIR}" ]]; then
    echo "Error: Expected top-level directory '${ARCHIVE_BASE}' inside archive." >&2
    exit 1
fi

REQUIRED_FILES=(
    "install.sh"
    "LICENSE"
    "README.md"
    "INSTALLATION.md"
    "PlasmaPlus-bin/qml/org/plasmaplus/private/libplasmaplusplugin.so"
    "PlasmaPlus-bin/qml/org/plasmaplus/private/qmldir"
    "PlasmaPlus-bin/effect/metadata.json"
    "PlasmaPlus-bin/effect/contents/ui/main.qml"
    "PlasmaPlus-bin/effect/contents/ui/OverviewScene.qml"
    "PlasmaPlus-bin/effect/contents/ui/PrimaryLayer.qml"
    "PlasmaPlus-bin/effect/contents/ui/AppGrid.qml"
    "PlasmaPlus-bin/kcm_plasmaplus.so"
    "PlasmaPlus-bin/kwin_plasmaplus_config.so"
    "PlasmaPlus-bin/plasmoid/metadata.json"
    "PlasmaPlus-bin/plasmoid/contents/ui/main.qml"
    "PlasmaPlus-bin/uninstall.sh"
    "PlasmaPlus-bin/BUILD_INFO.env"
)

for rel_path in "${REQUIRED_FILES[@]}"; do
    if [[ ! -f "${EXTRACTED_DIR}/${rel_path}" ]]; then
        echo "Error: Missing required package file: ${rel_path}" >&2
        exit 1
    fi
done

BIN_DIR="${EXTRACTED_DIR}/PlasmaPlus-bin"
# shellcheck source=/dev/null
source "${BIN_DIR}/BUILD_INFO.env"

if [[ "${BUILT_KWIN_ABI:-}" != "universal-declarative" ]]; then
    echo "Error: BUILD_INFO.env has invalid BUILT_KWIN_ABI='${BUILT_KWIN_ABI:-}' (expected 'universal-declarative')." >&2
    exit 1
fi
echo "Package metadata: ABI=${BUILT_KWIN_ABI}, Qt=${BUILT_QT_VERSION:-unknown}, Distro=${BUILT_DISTRO_ID:-unknown}"

echo "=== [Step C] ELF & cross-distro Qt ABI portability audit ==="
SO_FILES=(
    "${BIN_DIR}/qml/org/plasmaplus/private/libplasmaplusplugin.so"
    "${BIN_DIR}/kcm_plasmaplus.so"
    "${BIN_DIR}/kwin_plasmaplus_config.so"
)

for so in "${SO_FILES[@]}"; do
    echo "Checking ${so}..."
    ldd_out="$(ldd -r "${so}" 2>&1)"
    printf '%s\n' "${ldd_out}"
    if printf '%s\n' "${ldd_out}" | grep -qE "undefined symbol|not found"; then
        echo "Error: Unresolved symbol or missing shared library in ${so}" >&2
        exit 1
    fi
    if printf '%s\n' "${ldd_out}" | grep -qi 'libkwin'; then
        echo "Error: Forbidden libkwin dependency detected in ${so}" >&2
        exit 1
    fi
    echo "  [OK] Zero libkwin dependency in ${so}."

    if command -v readelf >/dev/null 2>&1; then
        ver_out="$(readelf -V "${so}" 2>/dev/null || true)"
        if printf '%s\n' "${ver_out}" | grep -qE 'Name:[[:space:]]+Qt_6\.[0-9]+'; then
            echo "Error: Minor-version Qt_6.XX ELF symbol lock detected in ${so}:" >&2
            printf '%s\n' "${ver_out}" | grep -E 'Name:[[:space:]]+Qt_6\.[0-9]+' >&2
            exit 1
        fi
        echo "  [OK] No Qt_6.XX minor-version ELF locks in ${so}."
    else
        echo "  [WARN] readelf not installed; skipping ELF version-tag check."
    fi

    if command -v nm >/dev/null 2>&1; then
        nm_out="$(nm -D --undefined-only "${so}" 2>/dev/null || true)"
        if printf '%s\n' "${nm_out}" | grep 'mkpath' | grep -q 'St8optional'; then
            echo "Error: Qt 6.10+ QDir::mkpath(..., std::optional) symbol detected in ${so}" >&2
            exit 1
        fi
        echo "  [OK] No QDir::mkpath(std::optional) symbol in ${so}."
    else
        echo "  [WARN] nm not installed; skipping undefined symbol audit."
    fi
done

echo "=== [Step D] Runtime dlopen(RTLD_NOW) + QPluginLoader + KPluginFactory + QQmlComponent smoke test ==="
SYS_LIBDIR=""
for lib_cand in "/usr/lib64" "/usr/lib/x86_64-linux-gnu" "/usr/lib"; do
    if [[ -e "${lib_cand}/libQt6Core.so.6" && -e "${lib_cand}/libKF6CoreAddons.so.6" ]]; then
        SYS_LIBDIR="${lib_cand}"
        break
    fi
done
if [[ -z "${SYS_LIBDIR}" ]]; then
    echo "Error: Could not locate Qt6/KF6 shared libraries for smoke test." >&2
    exit 1
fi

INC_PREFIX=""
for pfx in "" "${HOME}/.cache/plasma-plus-extension/sysroot"; do
    if [[ -d "${pfx}/usr/include/KF6/KCoreAddons" ]]; then
        INC_PREFIX="${pfx}"
        break
    fi
done
if [[ ! -d "${INC_PREFIX}/usr/include/KF6/KCoreAddons" ]]; then
    echo "Error: Could not locate KF6 KCoreAddons header directory for smoke test." >&2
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
    echo "Error: Could not locate Qt6 header directory for smoke test." >&2
    exit 1
fi

SMOKE_CPP="${TMP_DIR}/smoke_loader.cpp"
SMOKE_BIN="${TMP_DIR}/smoke_loader"
QML_STUBS_DIR="${TMP_DIR}/qml_stubs"

mkdir -p \
    "${QML_STUBS_DIR}/org/kde/kwin" \
    "${QML_STUBS_DIR}/org/kde/kwin/private/effects" \
    "${QML_STUBS_DIR}/org/kde/plasma/core" \
    "${QML_STUBS_DIR}/org/kde/plasma/plasmoid" \
    "${QML_STUBS_DIR}/org/kde/plasma/plasma5support"

cat > "${QML_STUBS_DIR}/org/kde/kwin/qmldir" << 'EOF'
module org.kde.kwin
singleton Workspace 1.0 Workspace.qml
singleton SceneView 1.0 SceneView.qml
SceneEffect 1.0 SceneEffect.qml
ShortcutHandler 1.0 ShortcutHandler.qml
SwipeGestureHandler 1.0 SwipeGestureHandler.qml
ScreenEdgeHandler 1.0 ScreenEdgeHandler.qml
WindowModel 1.0 WindowModel.qml
VirtualDesktopModel 1.0 VirtualDesktopModel.qml
WindowFilterModel 1.0 WindowFilterModel.qml
WindowThumbnail 1.0 WindowThumbnail.qml
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/Workspace.qml" << 'EOF'
pragma Singleton
import QtQuick
QtObject {
    property var screenOrder: []
    property var screens: []
    property var activeScreen: null
    property var activeWindow: null
    property var currentDesktop: null
    property var desktops: []
    property int desktopGridWidth: 1
    property int desktopGridHeight: 1
    property string currentActivity: ""
    property bool screenLocked: false
    signal windowActivated(var win)
    signal windowAdded(var win)
    function currentDesktopForScreen(s) { return null }
    function setCurrentDesktopForScreen(d, s) {}
    function screenAt(p) { return null }
    function sendClientToScreen(w, s) {}
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/SceneView.qml" << 'EOF'
pragma Singleton
import QtQuick
QtObject {
    property var screen: null
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/SceneEffect.qml" << 'EOF'
import QtQuick
QtObject {
    default property list<QtObject> data
    property bool visible: false
    property Component delegate
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/ShortcutHandler.qml" << 'EOF'
import QtQuick
QtObject {
    property string name
    property string text
    property string sequence
    signal activated()
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/SwipeGestureHandler.qml" << 'EOF'
import QtQuick
QtObject {
    enum Direction {
        Up = 0,
        Down = 1,
        Left = 2,
        Right = 3
    }
    property int direction: 0
    property int fingerCount: 3
    property real progress: 0.0
    signal activated()
    signal cancelled()
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/ScreenEdgeHandler.qml" << 'EOF'
import QtQuick
QtObject {
    enum Mode {
        Pointer = 0,
        Touch = 1
    }
    property int edge: 9
    property int mode: 0
    property bool enabled: true
    signal activated()
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/WindowModel.qml" << 'EOF'
import QtQuick
QtObject {}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/VirtualDesktopModel.qml" << 'EOF'
import QtQuick
QtObject {}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/WindowFilterModel.qml" << 'EOF'
import QtQuick
QtObject {
    enum WindowType {
        Desktop = 1,
        Dock = 2,
        Notification = 4,
        CriticalNotification = 8,
        AppletPopup = 16,
        PopupMenu = 32,
        DropdownMenu = 64,
        Tooltip = 128
    }
    property var activity
    property var desktop
    property string screenName
    property var windowModel
    property bool minimizedWindows: false
    property int windowType: 0
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/WindowThumbnail.qml" << 'EOF'
import QtQuick
Item {
    property var wId
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/private/effects/qmldir" << 'EOF'
module org.kde.kwin.private.effects
ExpoArea 1.0 ExpoArea.qml
WindowHeap 1.0 WindowHeap.qml
WindowHeapDelegate 1.0 WindowHeapDelegate.qml
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/private/effects/ExpoArea.qml" << 'EOF'
import QtQuick
Item {
    property var screen
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/private/effects/WindowHeap.qml" << 'EOF'
import QtQuick
Item {
    property var model
    property bool organized: false
    property int animationDuration: 0
    property bool animationEnabled: false
    property real padding: 0
    property Component delegate
    property var layout: null
    property bool dragActive: false
    property int selectedIndex: -1
    property int count: 0
    enum Direction { Left, Right, Up, Down }
    signal activated()
    function resetSelected() {}
    function selectNextItem(direction) { return false }
    function selectLastItem(direction) { return false }
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/kwin/private/effects/WindowHeapDelegate.qml" << 'EOF'
import QtQuick
Item {
    property var windowHeap
    property var layout
    property var contentItemParent
    property real partialActivationFactor: 1.0
    property bool closeButtonVisible: true
    property bool windowTitleVisible: true
    property real targetScale: 1.0
    property var window
    property int index: 0
    readonly property bool selected: false
    property var activeDragHandler: QtObject { property bool active: false }
    property Item contentItem: null
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/core/qmldir" << 'EOF'
module org.kde.plasma.core
singleton Types 1.0 Types.qml
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/core/Types.qml" << 'EOF'
pragma Singleton
import QtQuick
QtObject {
    enum FormFactor {
        Planar = 0,
        MediaCenter = 1,
        Horizontal = 2,
        Vertical = 3
    }
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/plasmoid/qmldir" << 'EOF'
module org.kde.plasma.plasmoid
PlasmoidItem 1.0 PlasmoidItem.qml
singleton Plasmoid 1.0 Plasmoid.qml
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/plasmoid/PlasmoidItem.qml" << 'EOF'
import QtQuick
Item {
    property Component preferredRepresentation
    property Component fullRepresentation
    property string toolTipMainText
    property string toolTipSubText
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/plasmoid/Plasmoid.qml" << 'EOF'
pragma Singleton
import QtQuick
QtObject {
    property int formFactor: 0
}
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/plasma5support/qmldir" << 'EOF'
module org.kde.plasma.plasma5support
DataSource 1.0 DataSource.qml
EOF

cat > "${QML_STUBS_DIR}/org/kde/plasma/plasma5support/DataSource.qml" << 'EOF'
import QtQuick
QtObject {
    property string engine
    property var connectedSources: []
    signal newData(string sourceName, var data)
    function disconnectSource(s) {}
    function connectSource(s) {}
}
EOF

cat > "${SMOKE_CPP}" << 'EOF'
#include <KPluginFactory>
#include <QApplication>
#include <QJsonObject>
#include <QPluginLoader>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQmlError>
#include <QQmlExtensionPlugin>
#include <QUrl>
#include <dlfcn.h>
#include <iostream>
#include <string>
#include <vector>

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    if (argc < 7) {
        std::cerr << "Usage: smoke_loader <qmlplugin.so> <kcm.so> <config.so> <qml_module_dir> <qml_stubs_dir> <qml_file>...\n";
        return 1;
    }
    const std::vector<std::string> paths = {argv[1], argv[2], argv[3]};
    for (size_t i = 0; i < paths.size(); ++i) {
        const std::string &p = paths[i];
        void *handle = dlopen(p.c_str(), RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            std::cerr << "dlopen(RTLD_NOW) failed for " << p << ": " << dlerror() << "\n";
            return 1;
        }
        dlclose(handle);

        QPluginLoader loader(QString::fromStdString(p));
        QObject *inst = loader.instance();
        if (!inst) {
            std::cerr << "QPluginLoader::instance() failed for " << p << ": "
                      << loader.errorString().toStdString() << "\n";
            return 1;
        }
        if (i == 0) {
            if (!qobject_cast<QQmlExtensionPlugin *>(inst)) {
                std::cerr << "qobject_cast<QQmlExtensionPlugin *> failed for " << p << "\n";
                return 1;
            }
        } else {
            const QJsonObject meta = loader.metaData().value(QStringLiteral("MetaData")).toObject();
            const QJsonObject kplugin = meta.value(QStringLiteral("KPlugin")).toObject();
            const QString name = kplugin.value(QStringLiteral("Name")).toString();
            const QString license = kplugin.value(QStringLiteral("License")).toString();
            if (name != QStringLiteral("Plasma Plus") || license != QStringLiteral("BSD-2-Clause")) {
                std::cerr << "Unexpected KPlugin metadata in " << p
                          << " (Name=" << name.toStdString()
                          << ", License=" << license.toStdString() << ")\n";
                return 1;
            }
            if (!qobject_cast<KPluginFactory *>(inst)) {
                std::cerr << "qobject_cast<KPluginFactory *> failed for " << p << "\n";
                return 1;
            }
        }
        std::cout << "[OK] Loaded and verified plugin: " << p << "\n";
    }

    QQmlEngine engine;
    engine.addImportPath(QString::fromLocal8Bit(argv[4]));
    engine.addImportPath(QString::fromLocal8Bit(argv[5]));
    for (int i = 6; i < argc; ++i) {
        const QUrl qmlUrl = QUrl::fromLocalFile(QString::fromLocal8Bit(argv[i]));
        QQmlComponent component(&engine, qmlUrl, QQmlComponent::PreferSynchronous);
        if (component.isError()) {
            std::cerr << "QQmlComponent failed for " << argv[i] << ":\n";
            for (const QQmlError &err : component.errors()) {
                std::cerr << "  " << err.toString().toStdString() << "\n";
            }
            return 1;
        }
        std::cout << "[OK] Compiled QML component: " << argv[i] << "\n";
    }
    return 0;
}
EOF

SMOKE_INC=(
    -I"${QT_INC_BASE}"
    -I"${QT_INC_BASE}/QtCore"
    -I"${QT_INC_BASE}/QtGui"
    -I"${QT_INC_BASE}/QtWidgets"
    -I"${QT_INC_BASE}/QtQml"
    -I"${INC_PREFIX}/usr/include/KF6/KCoreAddons"
)
if [[ -d "${INC_PREFIX}/usr/include/KF6" ]]; then
    SMOKE_INC+=(-I"${INC_PREFIX}/usr/include/KF6")
fi

g++ -std=c++20 -O2 -fPIC \
    "${SMOKE_INC[@]}" \
    "${SMOKE_CPP}" \
    "${SYS_LIBDIR}/libKF6CoreAddons.so.6" \
    "${SYS_LIBDIR}/libQt6Qml.so.6" \
    "${SYS_LIBDIR}/libQt6Widgets.so.6" \
    "${SYS_LIBDIR}/libQt6Gui.so.6" \
    "${SYS_LIBDIR}/libQt6Core.so.6" \
    -ldl \
    -o "${SMOKE_BIN}"

QT_QPA_PLATFORM=offscreen "${SMOKE_BIN}" \
    "${BIN_DIR}/qml/org/plasmaplus/private/libplasmaplusplugin.so" \
    "${BIN_DIR}/kcm_plasmaplus.so" \
    "${BIN_DIR}/kwin_plasmaplus_config.so" \
    "${BIN_DIR}/qml" \
    "${QML_STUBS_DIR}" \
    "${QML_STUBS_DIR}/org/kde/kwin/Workspace.qml" \
    "${BIN_DIR}/effect/contents/ui/"*.qml \
    "${BIN_DIR}/plasmoid/contents/ui/main.qml"

echo "=== [Step E] Running QML static lint ==="
QMLLINT_BIN=""
for cand in "qmllint-qt6" "qmllint" "/usr/lib/qt6/bin/qmllint" "/usr/lib64/qt6/bin/qmllint"; do
    if command -v "${cand}" >/dev/null 2>&1; then
        QMLLINT_BIN="${cand}"
        break
    elif [[ -x "${cand}" ]]; then
        QMLLINT_BIN="${cand}"
        break
    fi
done

if [[ -n "${QMLLINT_BIN}" ]]; then
    "${QMLLINT_BIN}" \
        -I "${BIN_DIR}/qml" \
        -I "${QML_STUBS_DIR}" \
        "${BIN_DIR}/effect/contents/ui/"*.qml \
        "${BIN_DIR}/plasmoid/contents/ui/main.qml"
    echo "[OK] QML lint passed."
else
    echo "[WARN] qmllint not found; skipping QML lint."
fi

echo "=== [Step F] Isolated HOME install.sh + backup restore + uninstall.sh round-trip ==="
MISMATCH_PKG="${TMP_DIR}/mismatch-pkg"
MISMATCH_HOME="${TMP_DIR}/mismatch-home"
mkdir -p "${MISMATCH_HOME}"
cp -a "${EXTRACTED_DIR}" "${MISMATCH_PKG}"
printf 'BUILT_KWIN_ABI="%s"\nBUILT_QT_VERSION="6.99.0"\nBUILT_DISTRO_ID="%s"\n' \
    "${BUILT_KWIN_ABI}" \
    "${BUILT_DISTRO_ID:-unknown}" > "${MISMATCH_PKG}/PlasmaPlus-bin/BUILD_INFO.env"
if HOME="${MISMATCH_HOME}" "${MISMATCH_PKG}/install.sh" --skip-deps >/dev/null 2>&1; then
    echo "Error: install.sh succeeded despite Qt 6.99.0 > host Qt version." >&2
    exit 1
fi
if [[ -e "${MISMATCH_HOME}/.config/environment.d/90-plasmaplus-plugins.conf" ]]; then
    echo "Error: install.sh created environment.d config despite Qt version mismatch." >&2
    exit 1
fi
echo "[OK] Qt minimum version rejection verified (6.99.0 rejected before creating files)."

FAKE_HOME="${TMP_DIR}/fake-home"
mkdir -p "${FAKE_HOME}/.config"

# Scene file from before the rename; the installer must clean it up
mkdir -p "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus/contents/ui"
touch "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus/contents/ui/Main.qml"

HOME="${FAKE_HOME}" "${EXTRACTED_DIR}/install.sh" --skip-deps

if [[ -e "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus/contents/ui/Main.qml" ]]; then
    echo "Error: install.sh left the obsolete Main.qml behind." >&2
    exit 1
fi

ENV_CONF="${FAKE_HOME}/.config/environment.d/90-plasmaplus-plugins.conf"
if [[ ! -f "${ENV_CONF}" ]] \
    || ! grep -qF "${FAKE_HOME}" "${ENV_CONF}" \
    || ! grep -qF "QT_PLUGIN_PATH=" "${ENV_CONF}" \
    || ! grep -qF "QML_IMPORT_PATH=" "${ENV_CONF}"; then
    echo "Error: Missing or invalid environment.d config: ${ENV_CONF}" >&2
    exit 1
fi

PLASMA_ENV_SH="${FAKE_HOME}/.config/plasma-workspace/env/90-plasmaplus-plugins.sh"
if [[ ! -f "${PLASMA_ENV_SH}" ]] \
    || ! grep -qF "${FAKE_HOME}" "${PLASMA_ENV_SH}" \
    || ! grep -qF "QT_PLUGIN_PATH" "${PLASMA_ENV_SH}" \
    || ! grep -qF "QML_IMPORT_PATH" "${PLASMA_ENV_SH}"; then
    echo "Error: Missing or invalid plasma-workspace/env script: ${PLASMA_ENV_SH}" >&2
    exit 1
fi
if grep -qE "QML2_IMPORT_PATH|[=:\"]/usr/" "${ENV_CONF}" "${PLASMA_ENV_SH}"; then
    echo "Error: System Qt paths or QML2_IMPORT_PATH must not be exported to the whole session." >&2
    exit 1
fi
if ! sh -n "${PLASMA_ENV_SH}"; then
    echo "Error: Syntax check (sh -n) failed for ${PLASMA_ENV_SH}" >&2
    exit 1
fi

INSTALLED_QT_PLUGINS=""
for qt_dir in "${FAKE_HOME}/.local/lib64/qt6/plugins" "${FAKE_HOME}/.local/lib/qt6/plugins"; do
    if [[ -d "${qt_dir}" ]]; then
        INSTALLED_QT_PLUGINS="${qt_dir}"
        break
    fi
done
if [[ -z "${INSTALLED_QT_PLUGINS}" ]]; then
    echo "Error: User Qt plugin directory was not created in ${FAKE_HOME}." >&2
    exit 1
fi

INSTALLED_QT_QML=""
for qml_dir in "${FAKE_HOME}/.local/lib64/qt6/qml" "${FAKE_HOME}/.local/lib/qt6/qml"; do
    if [[ -d "${qml_dir}" ]]; then
        INSTALLED_QT_QML="${qml_dir}"
        break
    fi
done
if [[ -z "${INSTALLED_QT_QML}" ]]; then
    echo "Error: User Qt QML directory was not created in ${FAKE_HOME}." >&2
    exit 1
fi

EXPECTED_INSTALLED=(
    "${INSTALLED_QT_QML}/org/plasmaplus/private/libplasmaplusplugin.so"
    "${INSTALLED_QT_QML}/org/plasmaplus/private/qmldir"
    "${INSTALLED_QT_PLUGINS}/plasma/kcms/systemsettings_qwidgets/kcm_plasmaplus.so"
    "${INSTALLED_QT_PLUGINS}/kwin/effects/configs/kwin_plasmaplus_config.so"
    "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus/metadata.json"
    "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus/contents/ui/main.qml"
    "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus/contents/ui/OverviewScene.qml"
    "${FAKE_HOME}/.local/share/plasma/plasmoids/org.plasmaplus.apps/metadata.json"
)
for inst_file in "${EXPECTED_INSTALLED[@]}"; do
    if [[ ! -f "${inst_file}" ]]; then
        echo "Error: Expected installed file missing: ${inst_file}" >&2
        exit 1
    fi
done

SETTINGS_LINK="${FAKE_HOME}/.local/bin/plasmaplus-settings"
if [[ ! -L "${SETTINGS_LINK}" ]]; then
    echo "Error: Expected settings symlink missing: ${SETTINGS_LINK}" >&2
    exit 1
fi

BACKUP_DIR="${FAKE_HOME}/.local/share/plasma-plus-extension/backup"
mkdir -p "${BACKUP_DIR}"
printf '[Plugins]\nplasmaplusEnabled=true\noverviewEnabled=true\n\n[Desktops]\nNumber=1\n' > "${BACKUP_DIR}/kwinrc.orig"
printf '[Desktops]\nNumber=4\n\n[ModifierOnlyShortcuts]\nMeta=x,PlasmaPlusToggle\n\n[Plugins]\nplasmaplusEnabled=true\noverviewEnabled=false\nzoomEnabled=false\nblurEnabled=false\n' > "${FAKE_HOME}/.config/kwinrc"
printf '[plasmashell]\nactivate application launcher=Meta\\tAlt+F1,Meta\\tAlt+F1,Launcher\n' > "${BACKUP_DIR}/kglobalshortcutsrc.orig"
printf '[kwin]\nPlasmaPlusToggle=Meta,Meta+W,Toggle\nWindow Close=Alt+F4,Alt+F4,Close\n\n[plasmashell]\nactivate application launcher=Alt+F1,Meta\\tAlt+F1,Launcher\n' > "${FAKE_HOME}/.config/kglobalshortcutsrc"

printf 'y\ny\n' | HOME="${FAKE_HOME}" "${FAKE_HOME}/.local/bin/PlasmaPlus/uninstall.sh"

# Only our own changes may be undone; settings changed after the snapshot must survive
check_line() {
    if ! grep -qxF -- "$2" "${FAKE_HOME}/.config/$1"; then
        echo "Error: uninstall.sh: expected '$2' in $1:" >&2
        cat "${FAKE_HOME}/.config/$1" >&2
        exit 1
    fi
}
check_no_text() {
    if grep -qF -- "$2" "${FAKE_HOME}/.config/$1"; then
        echo "Error: uninstall.sh: unexpected '$2' left in $1:" >&2
        cat "${FAKE_HOME}/.config/$1" >&2
        exit 1
    fi
}
check_line kwinrc "Number=4"
check_line kwinrc "blurEnabled=false"
check_line kwinrc "overviewEnabled=true"
check_no_text kwinrc "zoomEnabled"
check_no_text kwinrc "plasmaplusEnabled"
check_no_text kwinrc "PlasmaPlusToggle"
check_line kglobalshortcutsrc "Window Close=Alt+F4,Alt+F4,Close"
check_line kglobalshortcutsrc 'activate application launcher=Meta\tAlt+F1,Meta\tAlt+F1,Launcher'
check_no_text kglobalshortcutsrc "PlasmaPlus"
echo "[OK] uninstall.sh restores only Plasma Plus changes."

MUST_BE_REMOVED=(
    "${INSTALLED_QT_QML}/org/plasmaplus"
    "${INSTALLED_QT_PLUGINS}/plasma/kcms/systemsettings_qwidgets/kcm_plasmaplus.so"
    "${INSTALLED_QT_PLUGINS}/kwin/effects/configs/kwin_plasmaplus_config.so"
    "${FAKE_HOME}/.local/share/kwin/effects/plasmaplus"
    "${FAKE_HOME}/.local/share/plasma/plasmoids/org.plasmaplus.apps"
    "${ENV_CONF}"
    "${PLASMA_ENV_SH}"
    "${SETTINGS_LINK}"
    "${FAKE_HOME}/.local/bin/PlasmaPlus"
)
for rem_path in "${MUST_BE_REMOVED[@]}"; do
    if [[ -e "${rem_path}" || -L "${rem_path}" ]]; then
        echo "Error: Path was not removed by uninstall.sh: ${rem_path}" >&2
        exit 1
    fi
done

echo "=== [Step G] Headless KWin Wayland E2E Runtime Verification ==="
if command -v kwin_wayland >/dev/null 2>&1 && command -v dbus-run-session >/dev/null 2>&1; then
    RUNTIME_ARGS=()
    if [[ "${REQUIRE_OPENGL}" -eq 1 ]]; then
        RUNTIME_ARGS+=(--require-opengl)
    fi
    bash "${SCRIPT_DIR}/verify-kwin-runtime.sh" "${RUNTIME_ARGS[@]}" "${EXTRACTED_DIR}"
else
    if [[ "${REQUIRE_RUNTIME}" -eq 1 ]]; then
        echo "Error: --require-runtime specified, but kwin_wayland or dbus-run-session is missing." >&2
        exit 1
    fi
    echo "[WARN] kwin_wayland or dbus-run-session not found; skipping headless KWin runtime test."
fi

echo "[SUCCESS] All package verification checks passed for ${ARCHIVE_FILE}."
