#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP_DEPS=0
IGNORE_QT_VERSION=0

usage() {
    cat << 'EOF'
Usage: ./install.sh [OPTIONS]

Install Plasma Plus Extension for KDE Plasma 6 Wayland (user-space).

Options:
  --skip-deps            Skip distro package checks and dependency installation
  --ignore-qt-version    Bypass the minimum Qt 6 major.minor runtime version check
  --ignore-kwin-version  Compatibility alias for --ignore-qt-version
  -h, --help             Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-deps)
            SKIP_DEPS=1
            shift
            ;;
        --ignore-qt-version|--ignore-kwin-version)
            IGNORE_QT_VERSION=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
    esac
done

BIN_DIR=""
if [[ -d "${SCRIPT_DIR}/PlasmaPlus-bin" ]]; then
    BIN_DIR="${SCRIPT_DIR}/PlasmaPlus-bin"
elif [[ -f "${SCRIPT_DIR}/brand.env" ]]; then
    echo "Error: Prebuilt binaries not found next to install.sh." >&2
    echo "If installing from a source checkout, run ./scripts/build.sh first to generate the release archive, or extract the release tarball and run ./install.sh from there." >&2
    exit 1
else
    echo "Error: PlasmaPlus-bin directory not found in ${SCRIPT_DIR}." >&2
    exit 1
fi

# shellcheck source=brand.env
source "${BIN_DIR}/brand.env"

if [[ -f "${BIN_DIR}/BUILD_INFO.env" ]]; then
    # shellcheck source=/dev/null
    source "${BIN_DIR}/BUILD_INFO.env"
fi

clean_pkg_version() {
    local ver="$1"
    ver="${ver#*:}"
    ver="${ver%%-*}"
    ver="${ver%%+*}"
    ver="${ver%%~*}"
    printf '%s' "${ver}"
}

version_major_minor() {
    local ver=""
    ver="$(clean_pkg_version "$1")"
    if [[ "${ver}" =~ ^([0-9]+\.[0-9]+) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
    else
        printf '%s' "${ver}"
    fi
}

detect_host_qt_version() {
    local pkg=""
    local ver=""
    if command -v rpm >/dev/null 2>&1; then
        for pkg in libQt6Core6 qt6-core-devel qt6-base-devel qt6-qtbase qt6-qtbase-devel; do
            if ver="$(rpm -q --qf '%{VERSION}' "${pkg}" 2>/dev/null)" && [[ -n "${ver}" ]]; then
                clean_pkg_version "${ver}"
                return 0
            fi
        done
    fi
    if command -v dpkg-query >/dev/null 2>&1; then
        for pkg in libqt6core6t64 libqt6core6 qt6-base-dev; do
            if ver="$(dpkg-query -W -f='${Version}' "${pkg}" 2>/dev/null)" && [[ -n "${ver}" ]]; then
                clean_pkg_version "${ver}"
                return 0
            fi
        done
    fi
    if command -v pacman >/dev/null 2>&1; then
        local pac_out=""
        if pac_out="$(pacman -Q qt6-base 2>/dev/null)" && [[ -n "${pac_out}" ]]; then
            ver="${pac_out#* }"
            clean_pkg_version "${ver}"
            return 0
        fi
    fi
    local tool=""
    for tool in qtpaths6 qtpaths; do
        if command -v "${tool}" >/dev/null 2>&1; then
            ver="$("${tool}" --qt-version 2>/dev/null || true)"
            if [[ "${ver}" =~ ([0-9]+\.[0-9]+(\.[0-9]+)?) ]]; then
                printf '%s' "${BASH_REMATCH[1]}"
                return 0
            fi
        fi
    done
    if command -v qmake6 >/dev/null 2>&1; then
        ver="$(qmake6 -query QT_VERSION 2>/dev/null || true)"
        if [[ "${ver}" =~ ([0-9]+\.[0-9]+(\.[0-9]+)?) ]]; then
            printf '%s' "${BASH_REMATCH[1]}"
            return 0
        fi
    fi
    printf 'unknown'
}

HOST_QT_VERSION="$(detect_host_qt_version)"

if [[ -n "${BUILT_QT_VERSION:-}" && "${BUILT_QT_VERSION}" != "unknown" && -n "${HOST_QT_VERSION}" && "${HOST_QT_VERSION}" != "unknown" ]]; then
    BUILT_QT_MM="$(version_major_minor "${BUILT_QT_VERSION}")"
    HOST_QT_MM="$(version_major_minor "${HOST_QT_VERSION}")"
    if [[ "${BUILT_QT_MM}" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
        BUILT_QT_MAJ="${BASH_REMATCH[1]}"
        BUILT_QT_MIN="${BASH_REMATCH[2]}"
        if [[ "${HOST_QT_MM}" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
            HOST_QT_MAJ="${BASH_REMATCH[1]}"
            HOST_QT_MIN="${BASH_REMATCH[2]}"
            if (( BUILT_QT_MAJ > HOST_QT_MAJ || (BUILT_QT_MAJ == HOST_QT_MAJ && BUILT_QT_MIN > HOST_QT_MIN) )); then
                if [[ "${IGNORE_QT_VERSION}" -eq 0 ]]; then
                    echo "[ERROR] Host Qt 6 runtime is older than the package build Qt version!" >&2
                    echo "  Package built with Qt : ${BUILT_QT_MM} (${BUILT_QT_VERSION})" >&2
                    echo "  Host system Qt        : ${HOST_QT_MM} (${HOST_QT_VERSION})" >&2
                    echo "Qt 6 binary compatibility is forward-compatible (older build -> newer host), not backward-compatible." >&2
                    echo "Please download the universal release archive or build from source on this host with ./scripts/build.sh." >&2
                    echo "(Pass --ignore-qt-version only if you intentionally want to override this check.)" >&2
                    exit 1
                else
                    echo "[WARN] Bypassing Qt 6 minimum version check (--ignore-qt-version): package=${BUILT_QT_MM} (${BUILT_QT_VERSION}), host=${HOST_QT_MM} (${HOST_QT_VERSION})." >&2
                fi
            fi
        fi
    fi
fi

if [[ "${SKIP_DEPS}" -eq 0 ]]; then
    OS_ID="unknown"
    OS_ID_LIKE=""
    if [[ -f "/etc/os-release" ]]; then
        # shellcheck source=/dev/null
        read -r OS_ID OS_ID_LIKE < <(. /etc/os-release && printf '%s %s\n' "${ID:-unknown}" "${ID_LIKE:-}")
    fi
    OS_ID="${OS_ID,,}"
    OS_ID_LIKE="${OS_ID_LIKE,,}"

    RUNTIME_PACKAGES=()
    MISSING_PACKAGES=()

    if [[ "${OS_ID}" == opensuse* || " ${OS_ID_LIKE} " == *" opensuse "* || " ${OS_ID_LIKE} " == *" suse "* ]]; then
        RUNTIME_PACKAGES=(
            kwin6
            plasma6-workspace
            libQt6Quick6
            qt6-declarative-imports
            kf6-kirigami-imports
            kf6-kcmutils
            qt6-tools-qdbus
        )
        for pkg in "${RUNTIME_PACKAGES[@]}"; do
            if ! rpm -q "${pkg}" >/dev/null 2>&1; then
                MISSING_PACKAGES+=("${pkg}")
            fi
        done
        if [[ ${#MISSING_PACKAGES[@]} -gt 0 ]]; then
            echo "Installing missing runtime dependencies via zypper: ${MISSING_PACKAGES[*]}"
            sudo zypper install -y "${MISSING_PACKAGES[@]}"
        fi
    elif [[ "${OS_ID}" == "debian" || "${OS_ID}" == "ubuntu" || " ${OS_ID_LIKE} " == *" debian "* || " ${OS_ID_LIKE} " == *" ubuntu "* ]]; then
        RUNTIME_PACKAGES=(
            kwin-wayland
            kwin-common
            plasma-workspace
            libqt6quick6
            qml6-module-qtquick-effects
            qml6-module-org-kde-kirigami
            libkf6kcmutils6
            qdbus-qt6
        )
        for pkg in "${RUNTIME_PACKAGES[@]}"; do
            if [[ "$(dpkg-query -W -f='${Status}' "${pkg}" 2>/dev/null || true)" != "install ok installed" ]]; then
                MISSING_PACKAGES+=("${pkg}")
            fi
        done
        if [[ ${#MISSING_PACKAGES[@]} -gt 0 ]]; then
            echo "Installing missing runtime dependencies via apt-get: ${MISSING_PACKAGES[*]}"
            sudo apt-get update
            sudo apt-get install -y "${MISSING_PACKAGES[@]}"
        fi
    elif [[ "${OS_ID}" == fedora* || " ${OS_ID_LIKE} " == *" fedora "* ]]; then
        RUNTIME_PACKAGES=(
            kwin-wayland
            plasma-workspace
            qt6-qtdeclarative
            kf6-kcmutils
            qt6-qttools
        )
        for pkg in "${RUNTIME_PACKAGES[@]}"; do
            if ! rpm -q "${pkg}" >/dev/null 2>&1; then
                MISSING_PACKAGES+=("${pkg}")
            fi
        done
        if [[ ${#MISSING_PACKAGES[@]} -gt 0 ]]; then
            echo "Installing missing runtime dependencies via dnf: ${MISSING_PACKAGES[*]}"
            sudo dnf install -y "${MISSING_PACKAGES[@]}"
        fi
    elif [[ "${OS_ID}" == arch* || "${OS_ID}" == "cachyos" || "${OS_ID}" == "endeavouros" || "${OS_ID}" == "manjaro" || " ${OS_ID_LIKE} " == *" arch "* ]]; then
        RUNTIME_PACKAGES=(
            kwin
            plasma-workspace
            qt6-declarative
            kcmutils
            qt6-tools
        )
        for pkg in "${RUNTIME_PACKAGES[@]}"; do
            if ! pacman -Qi "${pkg}" >/dev/null 2>&1; then
                MISSING_PACKAGES+=("${pkg}")
            fi
        done
        if [[ ${#MISSING_PACKAGES[@]} -gt 0 ]]; then
            echo "Installing missing runtime dependencies via pacman: ${MISSING_PACKAGES[*]}"
            sudo pacman -S --needed --noconfirm "${MISSING_PACKAGES[@]}"
        fi
    else
        echo "[INFO] Detected OS '${OS_ID}'. Automatic dependency verification supports openSUSE, Debian/Ubuntu, Fedora, and Arch."
        echo "[INFO] Ensure KDE Plasma 6, KWin 6, Qt 6 Quick, KF6 KCMUtils, and qdbus6 are installed, then re-run with:"
        echo "       ./install.sh --skip-deps"
        exit 1
    fi
fi

canonicalize_dir() {
    local dir="$1"
    if [[ -z "${dir}" ]]; then
        return 0
    fi
    if command -v realpath >/dev/null 2>&1; then
        realpath -- "${dir}" 2>/dev/null || printf '%s\n' "${dir}"
    elif command -v readlink >/dev/null 2>&1; then
        readlink -f -- "${dir}" 2>/dev/null || printf '%s\n' "${dir}"
    elif [[ -d "${dir}" ]]; then
        (cd -P -- "${dir}" && pwd -P) 2>/dev/null || printf '%s\n' "${dir}"
    else
        printf '%s\n' "${dir}"
    fi
}

SYS_QT_PLUGINS=""
if command -v qtpaths6 >/dev/null 2>&1; then
    SYS_QT_PLUGINS="$(qtpaths6 --plugin-dir 2>/dev/null || true)"
    if [[ -z "${SYS_QT_PLUGINS}" ]]; then
        SYS_QT_PLUGINS="$(qtpaths6 --query QT_INSTALL_PLUGINS 2>/dev/null || true)"
    fi
elif command -v qtpaths >/dev/null 2>&1; then
    SYS_QT_PLUGINS="$(qtpaths --plugin-dir 2>/dev/null || true)"
    if [[ -z "${SYS_QT_PLUGINS}" ]]; then
        SYS_QT_PLUGINS="$(qtpaths --query QT_INSTALL_PLUGINS 2>/dev/null || true)"
    fi
fi
if [[ -z "${SYS_QT_PLUGINS}" ]]; then
    for qt_plug_cand in "/usr/lib64/qt6/plugins" "/usr/lib/x86_64-linux-gnu/qt6/plugins" "/usr/lib/qt6/plugins"; do
        if [[ -d "${qt_plug_cand}" ]]; then
            SYS_QT_PLUGINS="${qt_plug_cand}"
            break
        fi
    done
fi
if [[ -z "${SYS_QT_PLUGINS}" ]]; then
    SYS_QT_PLUGINS="/usr/lib/qt6/plugins"
fi
SYS_QT_PLUGINS="$(canonicalize_dir "${SYS_QT_PLUGINS}")"

if [[ "${SYS_QT_PLUGINS}" == "/usr/lib64/qt6/plugins" ]]; then
    USER_QT_PLUGINS="${HOME}/.local/lib64/qt6/plugins"
else
    USER_QT_PLUGINS="${HOME}/.local/lib/qt6/plugins"
fi

SYS_QT_QML=""
if command -v qtpaths6 >/dev/null 2>&1; then
    SYS_QT_QML="$(qtpaths6 --query QT_INSTALL_QML 2>/dev/null || true)"
elif command -v qtpaths >/dev/null 2>&1; then
    SYS_QT_QML="$(qtpaths --query QT_INSTALL_QML 2>/dev/null || true)"
fi
if [[ -z "${SYS_QT_QML}" ]]; then
    for qt_qml_cand in "/usr/lib64/qt6/qml" "/usr/lib/x86_64-linux-gnu/qt6/qml" "/usr/lib/qt6/qml"; do
        if [[ -d "${qt_qml_cand}" ]]; then
            SYS_QT_QML="${qt_qml_cand}"
            break
        fi
    done
fi
if [[ -z "${SYS_QT_QML}" ]]; then
    SYS_QT_QML="/usr/lib/qt6/qml"
fi
SYS_QT_QML="$(canonicalize_dir "${SYS_QT_QML}")"

if [[ "${SYS_QT_QML}" == "/usr/lib64/qt6/qml" ]]; then
    USER_QT_QML="${HOME}/.local/lib64/qt6/qml"
else
    USER_QT_QML="${HOME}/.local/lib/qt6/qml"
fi

if [[ -L "${USER_QT_PLUGINS}" ]]; then
    rm -f "${USER_QT_PLUGINS}"
fi
if [[ -L "${USER_QT_QML}" ]]; then
    rm -f "${USER_QT_QML}"
fi

# Clean up any stale legacy C++ KWin effect binary from earlier versions
rm -f \
    "${HOME}/.local/lib64/qt6/plugins/kwin/effects/plugins/plasmaplus.so" \
    "${HOME}/.local/lib/qt6/plugins/kwin/effects/plugins/plasmaplus.so"

mkdir -p \
    "${USER_QT_QML}/${QML_MODULE_REL_DIR}" \
    "${USER_QT_PLUGINS}/plasma/kcms/systemsettings_qwidgets" \
    "${USER_QT_PLUGINS}/kwin/effects/configs" \
    "${HOME}/.local/share/kwin/effects/${EFFECT_ID}/contents/ui" \
    "${HOME}/.local/share/plasma/plasmoids/${PLASMOID_ID}/contents/ui" \
    "${HOME}/.local/bin/${APP_INSTALL_DIR_NAME}" \
    "${HOME}/.config/environment.d" \
    "${HOME}/.config/plasma-workspace/env"

cat > "${HOME}/.config/environment.d/${ENV_CONF_NAME}" << EOF
QT_PLUGIN_PATH=${USER_QT_PLUGINS}:${SYS_QT_PLUGINS}
QML_IMPORT_PATH=${USER_QT_QML}:${SYS_QT_QML}
QML2_IMPORT_PATH=${USER_QT_QML}:${SYS_QT_QML}
EOF

cat > "${HOME}/.config/plasma-workspace/env/${PLASMA_ENV_SH_NAME}" << EOF
# Sourced by startplasma-wayland on every Plasma login (including quick relogins).
case ":\${QT_PLUGIN_PATH:-}:" in
    *:"${USER_QT_PLUGINS}":*) ;;
    *)
        if [ -n "\${QT_PLUGIN_PATH:-}" ]; then
            QT_PLUGIN_PATH="${USER_QT_PLUGINS}:${SYS_QT_PLUGINS}:\${QT_PLUGIN_PATH}"
        else
            QT_PLUGIN_PATH="${USER_QT_PLUGINS}:${SYS_QT_PLUGINS}"
        fi
        ;;
esac
case ":\${QML_IMPORT_PATH:-}:" in
    *:"${USER_QT_QML}":*) ;;
    *)
        if [ -n "\${QML_IMPORT_PATH:-}" ]; then
            QML_IMPORT_PATH="${USER_QT_QML}:${SYS_QT_QML}:\${QML_IMPORT_PATH}"
        else
            QML_IMPORT_PATH="${USER_QT_QML}:${SYS_QT_QML}"
        fi
        ;;
esac
case ":\${QML2_IMPORT_PATH:-}:" in
    *:"${USER_QT_QML}":*) ;;
    *)
        if [ -n "\${QML2_IMPORT_PATH:-}" ]; then
            QML2_IMPORT_PATH="${USER_QT_QML}:${SYS_QT_QML}:\${QML2_IMPORT_PATH}"
        else
            QML2_IMPORT_PATH="${USER_QT_QML}:${SYS_QT_QML}"
        fi
        ;;
esac
export QT_PLUGIN_PATH QML_IMPORT_PATH QML2_IMPORT_PATH
EOF
chmod 644 "${HOME}/.config/plasma-workspace/env/${PLASMA_ENV_SH_NAME}"

install_file_atomic() {
    local src="$1"
    local dst="$2"
    local mode="${3:-0644}"
    local tmp=""
    tmp="$(mktemp "${dst}.tmp.XXXXXX")"
    cp "${src}" "${tmp}"
    chmod "${mode}" "${tmp}"
    mv -f "${tmp}" "${dst}"
}

install_file_atomic "${BIN_DIR}/qml/${QML_MODULE_REL_DIR}/${QML_PLUGIN_SO}" "${USER_QT_QML}/${QML_MODULE_REL_DIR}/${QML_PLUGIN_SO}" 0755
install_file_atomic "${BIN_DIR}/qml/${QML_MODULE_REL_DIR}/qmldir" "${USER_QT_QML}/${QML_MODULE_REL_DIR}/qmldir" 0644
install_file_atomic "${BIN_DIR}/${KCM_SO}" "${USER_QT_PLUGINS}/plasma/kcms/systemsettings_qwidgets/${KCM_SO}" 0755
install_file_atomic "${BIN_DIR}/${EFFECT_CFG_SO}" "${USER_QT_PLUGINS}/kwin/effects/configs/${EFFECT_CFG_SO}" 0755
install_file_atomic "${BIN_DIR}/effect/metadata.json" "${HOME}/.local/share/kwin/effects/${EFFECT_ID}/metadata.json" 0644
install_file_atomic "${BIN_DIR}/effect/contents/ui/main.qml" "${HOME}/.local/share/kwin/effects/${EFFECT_ID}/contents/ui/main.qml" 0644
install_file_atomic "${BIN_DIR}/effect/contents/ui/Main.qml" "${HOME}/.local/share/kwin/effects/${EFFECT_ID}/contents/ui/Main.qml" 0644
install_file_atomic "${BIN_DIR}/plasmoid/metadata.json" "${HOME}/.local/share/plasma/plasmoids/${PLASMOID_ID}/metadata.json" 0644
install_file_atomic "${BIN_DIR}/plasmoid/contents/ui/main.qml" "${HOME}/.local/share/plasma/plasmoids/${PLASMOID_ID}/contents/ui/main.qml" 0644

install_file_atomic "${BIN_DIR}/brand.env" "${HOME}/.local/bin/${APP_INSTALL_DIR_NAME}/brand.env" 0644
install_file_atomic "${BIN_DIR}/${APP_CMD_NAME}.sh" "${HOME}/.local/bin/${APP_INSTALL_DIR_NAME}/${APP_CMD_NAME}.sh" 0755
install_file_atomic "${BIN_DIR}/uninstall.sh" "${HOME}/.local/bin/${APP_INSTALL_DIR_NAME}/uninstall.sh" 0755

ln -sfn "${HOME}/.local/bin/${APP_INSTALL_DIR_NAME}/${APP_CMD_NAME}.sh" "${HOME}/.local/bin/${APP_CMD_NAME}"

if command -v kwriteconfig6 >/dev/null 2>&1; then
    kwriteconfig6 --file kwinrc --group Plugins --key "${EFFECT_ID}Enabled" true
elif command -v kwriteconfig5 >/dev/null 2>&1; then
    kwriteconfig5 --file kwinrc --group Plugins --key "${EFFECT_ID}Enabled" true
fi

build_live_path() {
    local current_val="$1"
    local user_dir="$2"
    local sys_dir="$3"
    if [[ ":${current_val}:" == *":${user_dir}:"* ]]; then
        printf '%s' "${current_val}"
    elif [[ -n "${current_val}" ]]; then
        local out="${user_dir}:${sys_dir}"
        local -a parts=()
        local part=""
        IFS=':' read -r -a parts <<< "${current_val}"
        for part in "${parts[@]}"; do
            if [[ -n "${part}" && ":${out}:" != *":${part}:"* ]]; then
                out="${out}:${part}"
            fi
        done
        printf '%s' "${out}"
    else
        printf '%s' "${user_dir}:${sys_dir}"
    fi
}

REAL_USER_HOME="$(getent passwd "$(id -u)" | cut -d: -f6 2>/dev/null || true)"
if [[ -n "${REAL_USER_HOME}" && "${HOME}" == "${REAL_USER_HOME}" && -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    LIVE_QT_PLUGIN_PATH="$(build_live_path "${QT_PLUGIN_PATH:-}" "${USER_QT_PLUGINS}" "${SYS_QT_PLUGINS}")"
    LIVE_QML_IMPORT_PATH="$(build_live_path "${QML_IMPORT_PATH:-}" "${USER_QT_QML}" "${SYS_QT_QML}")"
    LIVE_QML2_IMPORT_PATH="$(build_live_path "${QML2_IMPORT_PATH:-}" "${USER_QT_QML}" "${SYS_QT_QML}")"

    if command -v systemctl >/dev/null 2>&1; then
        systemctl --user set-environment \
            "QT_PLUGIN_PATH=${LIVE_QT_PLUGIN_PATH}" \
            "QML_IMPORT_PATH=${LIVE_QML_IMPORT_PATH}" \
            "QML2_IMPORT_PATH=${LIVE_QML2_IMPORT_PATH}" >/dev/null 2>&1 || true
    fi
    if command -v dbus-update-activation-environment >/dev/null 2>&1; then
        dbus-update-activation-environment --systemd \
            "QT_PLUGIN_PATH=${LIVE_QT_PLUGIN_PATH}" \
            "QML_IMPORT_PATH=${LIVE_QML_IMPORT_PATH}" \
            "QML2_IMPORT_PATH=${LIVE_QML2_IMPORT_PATH}" >/dev/null 2>&1 || true
    fi
fi

echo ""
echo "[SUCCESS] ${APP_DISPLAY_NAME} installed and enabled successfully."
echo "Next steps:"
echo "  1. Log out and log back in for kwin_wayland to load the installed/updated ${APP_DISPLAY_NAME}."
echo "     (${APP_DISPLAY_NAME} will be active immediately via Meta+W, Meta+A, and touchpad gestures.)"
echo "  2. Optionally open System Settings -> Window Management -> ${APP_DISPLAY_NAME} (or run '${APP_CMD_NAME}')"
echo "     and click 'Apply Recommended Setup' to bind standalone Meta and disable conflicting stock effects (with automatic backup)."
echo "  3. Uninstall anytime via: ~/.local/bin/${APP_INSTALL_DIR_NAME}/uninstall.sh"
