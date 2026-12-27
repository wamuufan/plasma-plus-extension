#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SRC_DIR="${ROOT_DIR}/src"

# shellcheck source=brand.env
source "${SCRIPT_DIR}/brand.env"

TARGET_LABEL="${TARGET_LABEL:-}"
RUN_TESTS=0

usage() {
    cat << 'EOF'
Usage: ./scripts/build.sh [OPTIONS]

Build Plasma Plus QML plugin, KWin declarative effect package, and KCM plugins,
and package a release tarball.

Options:
  --target <label>   Set target archive label (e.g. tumbleweed, debian13)
  --with-tests       Also build and run the unit tests in tests/
  -h, --help         Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --target)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "Error: --target requires a non-empty label argument." >&2
                exit 1
            fi
            TARGET_LABEL="$2"
            shift 2
            ;;
        --with-tests)
            RUN_TESTS=1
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

is_valid_target_label() {
    local label="$1"
    local LC_ALL=C
    [[ "${label}" =~ ^[A-Za-z0-9._-]+$ ]]
}

if [[ -n "${TARGET_LABEL}" ]]; then
    if ! is_valid_target_label "${TARGET_LABEL}"; then
        echo "Error: Invalid target label '${TARGET_LABEL}' (allowed: A-Z, a-z, 0-9, ., _, -)." >&2
        exit 1
    fi
    ARCHIVE_OUT_NAME="${ARCHIVE_PREFIX}-${TARGET_LABEL}-x86_64"
else
    ARCHIVE_OUT_NAME="${ARCHIVE_BASENAME}"
fi

CACHE_ROOT="${HOME}/.cache/${APP_SLUG}"
RPM_CACHE_DIR="${CACHE_ROOT}/rpm-cache"
STAGE_ROOT="${ROOT_DIR}/target/dist-pkg"
BUILD_DIR="${STAGE_ROOT}/.build"
PKG_STAGE="${STAGE_ROOT}/${ARCHIVE_OUT_NAME}"
BIN_STAGE="${PKG_STAGE}/${APP_BIN_DIR_NAME}"

cleanup() {
    if [[ -n "${STAGE_ROOT:-}" && -d "${STAGE_ROOT}" ]]; then
        rm -rf "${STAGE_ROOT:?}"
    fi
}
trap cleanup EXIT

DEVEL_PACKAGES=(
    qt6-base-devel
    qt6-base-common-devel
    qt6-core-devel
    qt6-gui-devel
    qt6-widgets-devel
    qt6-dbus-devel
    qt6-network-devel
    qt6-declarative-devel
    qt6-qml-devel
    qt6-quick-devel
    kf6-kcoreaddons-devel
    kf6-kconfig-devel
    kf6-kglobalaccel-devel
    kf6-ki18n-devel
    kf6-kcmutils-devel
    kf6-kconfigwidgets-devel
)

find_moc_for_prefix() {
    local prefix="$1"
    local -a candidates=(
        "${prefix}/usr/libexec/qt6/moc"
        "${prefix}/usr/lib/qt6/libexec/moc"
        "${prefix}/usr/lib64/qt6/libexec/moc"
        "${prefix}/usr/lib/x86_64-linux-gnu/qt6/libexec/moc"
        "${prefix}/usr/lib/qt6/moc"
    )
    local cand
    for cand in "${candidates[@]}"; do
        if [[ -x "${cand}" ]]; then
            printf '%s' "${cand}"
            return 0
        fi
    done

    if [[ -z "${prefix}" ]]; then
        local cmd_moc=""
        if cmd_moc="$(command -v moc-qt6 2>/dev/null)" && [[ -x "${cmd_moc}" ]]; then
            printf '%s' "${cmd_moc}"
            return 0
        fi
        if cmd_moc="$(command -v moc 2>/dev/null)" && [[ -x "${cmd_moc}" ]]; then
            local moc_ver=""
            moc_ver="$("${cmd_moc}" -v 2>/dev/null || true)"
            if [[ "${moc_ver}" == *" 6."* ]]; then
                printf '%s' "${cmd_moc}"
                return 0
            fi
        fi
    fi
    return 1
}

find_qt_inc_base() {
    local prefix="$1"
    if [[ -d "${prefix}/usr/include/x86_64-linux-gnu/qt6/QtCore" ]]; then
        printf '%s' "${prefix}/usr/include/x86_64-linux-gnu/qt6"
        return 0
    fi
    if [[ -d "${prefix}/usr/include/qt6/QtCore" ]]; then
        printf '%s' "${prefix}/usr/include/qt6"
        return 0
    fi
    return 1
}

ensure_sysroot() {
    local sys_moc=""
    local sys_qt_inc=""
    sys_moc="$(find_moc_for_prefix "${SYSROOT}" || find_moc_for_prefix "" || true)"
    sys_qt_inc="$(find_qt_inc_base "${SYSROOT}" || true)"

    if [[ -n "${sys_moc}" && -x "${sys_moc}" && -n "${sys_qt_inc}" && -d "${sys_qt_inc}/QtNetwork" && -d "${SYSROOT}/usr/include/KF6/KCMUtils" && -d "${SYSROOT}/usr/include/KF6/KConfigWidgets" ]]; then
        MOC="${sys_moc}"
        QT_INC_BASE="${sys_qt_inc}"
        return 0
    fi

    if ! command -v zypper >/dev/null 2>&1; then
        echo "Error: Missing Qt6/KF6 development headers and zypper is not available for rootless sysroot bootstrap." >&2
        echo "Install your distro's Qt 6 and KF6 development packages and re-run ./scripts/build.sh." >&2
        exit 1
    fi

    echo "Bootstrapping rootless sysroot at ${SYSROOT}..."
    mkdir -p "${RPM_CACHE_DIR}" "${SYSROOT}"

    if ! zypper --pkg-cache-dir "${RPM_CACHE_DIR}" --no-refresh download "${DEVEL_PACKAGES[@]}"; then
        zypper --pkg-cache-dir "${RPM_CACHE_DIR}" download "${DEVEL_PACKAGES[@]}"
    fi

    local -a rpm_files=()
    local rpm_file
    while IFS= read -r -d '' rpm_file; do
        rpm_files+=("${rpm_file}")
    done < <(find "${RPM_CACHE_DIR}" -type f -name '*.rpm' -print0)

    if [[ ${#rpm_files[@]} -eq 0 ]]; then
        echo "Error: no RPM packages found in ${RPM_CACHE_DIR}" >&2
        exit 1
    fi

    for rpm_file in "${rpm_files[@]}"; do
        (
            cd "${SYSROOT}"
            rpm2cpio "${rpm_file}" | cpio -idmu --quiet
        )
    done

    MOC="$(find_moc_for_prefix "${SYSROOT}" || find_moc_for_prefix "" || true)"
    QT_INC_BASE="$(find_qt_inc_base "${SYSROOT}" || true)"
    if [[ -z "${MOC}" || ! -x "${MOC}" ]]; then
        echo "Error: Qt6 moc not found after sysroot extraction" >&2
        exit 1
    fi
    if [[ -z "${QT_INC_BASE}" ]]; then
        echo "Error: Qt6 include directory not found after sysroot extraction" >&2
        exit 1
    fi
}

SYS_MOC="$(find_moc_for_prefix "" || true)"
SYS_QT_INC_BASE="$(find_qt_inc_base "" || true)"

if [[ -n "${SYS_QT_INC_BASE}" && -d "/usr/include/KF6/KCMUtils" && -d "/usr/include/KF6/KConfigWidgets" && -n "${SYS_MOC}" ]]; then
    SYSROOT=""
    MOC="${SYS_MOC}"
    QT_INC_BASE="${SYS_QT_INC_BASE}"
    echo "Using system-installed Qt6/KF6 development headers."
else
    SYSROOT="${CACHE_ROOT}/sysroot"
    MOC=""
    QT_INC_BASE=""
    ensure_sysroot
fi

SYS_LIBDIR=""
for libdir_cand in "/usr/lib64" "/usr/lib/x86_64-linux-gnu" "/usr/lib"; do
    if [[ -e "${libdir_cand}/libQt6Core.so.6" ]]; then
        SYS_LIBDIR="${libdir_cand}"
        break
    fi
done
if [[ -z "${SYS_LIBDIR}" ]]; then
    echo "Error: libQt6Core.so.6 not found in standard library directories." >&2
    exit 1
fi

rm -rf "${STAGE_ROOT:?}"
mkdir -p \
    "${BUILD_DIR}" \
    "${BIN_STAGE}/qml/${QML_MODULE_REL_DIR}" \
    "${BIN_STAGE}/effect/contents/ui" \
    "${BIN_STAGE}/plasmoid/contents/ui"

QML_INC_FLAGS=(
    -I"${SRC_DIR}"
    -I"${BUILD_DIR}"
    -I"${SYSROOT}/usr/include"
    -I"${QT_INC_BASE}"
    -I"${QT_INC_BASE}/QtCore"
    -I"${QT_INC_BASE}/QtGui"
    -I"${QT_INC_BASE}/QtQml"
    -I"${QT_INC_BASE}/QtDBus"
)
if [[ -d "${SYSROOT}/usr/include/KF6" ]]; then
    QML_INC_FLAGS+=(-I"${SYSROOT}/usr/include/KF6")
fi
QML_INC_FLAGS+=(
    -I"${SYSROOT}/usr/include/KF6/KCoreAddons"
    -I"${SYSROOT}/usr/include/KF6/KConfig"
    -I"${SYSROOT}/usr/include/KF6/KConfigCore"
)

# Compile jobs run side by side; one job needs up to ~0.5 GB of memory
MAX_JOBS="$(nproc 2>/dev/null || echo 2)"
if (( MAX_JOBS > 8 )); then
    MAX_JOBS=8
fi
JOB_PIDS=()

wait_for_jobs() {
    local pid=""
    local failed=0
    for pid in "${JOB_PIDS[@]}"; do
        wait "${pid}" || failed=1
    done
    JOB_PIDS=()
    if (( failed )); then
        echo "Error: Compilation failed." >&2
        exit 1
    fi
}

start_job() {
    if (( ${#JOB_PIDS[@]} >= MAX_JOBS )); then
        wait "${JOB_PIDS[0]}" || { echo "Error: Compilation failed." >&2; exit 1; }
        JOB_PIDS=("${JOB_PIDS[@]:1}")
    fi
    "$@" &
    JOB_PIDS+=("$!")
}

PLUGIN_CXXFLAGS=(
    -std=c++20 -O2 -fPIC -Wall -Wextra
    -fvisibility=hidden -fvisibility-inlines-hidden
    -DQT_NO_DEBUG -DQT_PLUGIN -DQT_NO_VERSION_TAGGING
)

echo "Running moc for ${QML_PLUGIN_SO}..."
for header in applistmodel searchmodel panelclicker overviewcontroller; do
    "${MOC}" "${QML_INC_FLAGS[@]}" "${SRC_DIR}/${header}.h" -o "${BUILD_DIR}/moc_${header}.cpp"
done
"${MOC}" "${QML_INC_FLAGS[@]}" "${SRC_DIR}/qmlplugin.cpp" -o "${BUILD_DIR}/qmlplugin.moc"
if [[ ! -s "${BUILD_DIR}/qmlplugin.moc" ]]; then
    echo "Error: moc failed to generate non-empty qmlplugin.moc" >&2
    exit 1
fi

echo "Compiling ${QML_PLUGIN_SO}..."
QML_SOURCES=(
    "${SRC_DIR}/applistmodel.cpp"
    "${SRC_DIR}/calculator.cpp"
    "${SRC_DIR}/searchmodel.cpp"
    "${SRC_DIR}/panelclicker.cpp"
    "${SRC_DIR}/overviewcontroller.cpp"
    "${SRC_DIR}/qmlplugin.cpp"
    "${BUILD_DIR}/moc_applistmodel.cpp"
    "${BUILD_DIR}/moc_searchmodel.cpp"
    "${BUILD_DIR}/moc_panelclicker.cpp"
    "${BUILD_DIR}/moc_overviewcontroller.cpp"
)
QML_OBJECTS=()
for source in "${QML_SOURCES[@]}"; do
    object="${BUILD_DIR}/$(basename "${source}" .cpp).o"
    QML_OBJECTS+=("${object}")
    start_job g++ "${PLUGIN_CXXFLAGS[@]}" "${QML_INC_FLAGS[@]}" -c "${source}" -o "${object}"
done

TEST_LIBS=(
    "${SYS_LIBDIR}/libKF6CoreAddons.so.6"
    "${SYS_LIBDIR}/libKF6ConfigCore.so.6"
    "${SYS_LIBDIR}/libQt6DBus.so.6"
    "${SYS_LIBDIR}/libQt6Gui.so.6"
    "${SYS_LIBDIR}/libQt6Core.so.6"
)
if [[ "${RUN_TESTS}" -eq 1 ]]; then
    TEST_CXXFLAGS=(
        -std=c++20 -O1 -g -fPIC -D_GLIBCXX_ASSERTIONS -DQT_FORCE_ASSERTS
        '-DPLASMAPLUS_SYSTEM_FLATPAK_APPS_DIR="/nonexistent/flatpak/applications"'
    )
    TEST_OBJECTS=()
    for source in \
        "${ROOT_DIR}/tests/applistmodel_test.cpp" \
        "${SRC_DIR}/applistmodel.cpp" \
        "${SRC_DIR}/calculator.cpp" \
        "${SRC_DIR}/searchmodel.cpp" \
        "${BUILD_DIR}/moc_applistmodel.cpp" \
        "${BUILD_DIR}/moc_searchmodel.cpp"; do
        object="${BUILD_DIR}/test_$(basename "${source}" .cpp).o"
        TEST_OBJECTS+=("${object}")
        start_job g++ "${TEST_CXXFLAGS[@]}" "${QML_INC_FLAGS[@]}" -c "${source}" -o "${object}"
    done
fi

KCM_INC_FLAGS=(
    -I"${SRC_DIR}"
    -I"${SRC_DIR}/kcm"
    -I"${BUILD_DIR}"
    -I"${SYSROOT}/usr/include"
    -I"${QT_INC_BASE}"
    -I"${QT_INC_BASE}/QtCore"
    -I"${QT_INC_BASE}/QtGui"
    -I"${QT_INC_BASE}/QtWidgets"
    -I"${QT_INC_BASE}/QtDBus"
)
if [[ -d "${SYSROOT}/usr/include/KF6" ]]; then
    KCM_INC_FLAGS+=(-I"${SYSROOT}/usr/include/KF6")
fi
KCM_INC_FLAGS+=(
    -I"${SYSROOT}/usr/include/KF6/KCMUtils"
)
if [[ -d "${SYSROOT}/usr/include/KF6/KCMUtilsCore" ]]; then
    KCM_INC_FLAGS+=(-I"${SYSROOT}/usr/include/KF6/KCMUtilsCore")
fi
KCM_INC_FLAGS+=(
    -I"${SYSROOT}/usr/include/KF6/KCoreAddons"
    -I"${SYSROOT}/usr/include/KF6/KConfig"
    -I"${SYSROOT}/usr/include/KF6/KConfigCore"
    -I"${SYSROOT}/usr/include/KF6/KGlobalAccel"
)
if [[ -d "${SYSROOT}/usr/include/KF6/KConfigGui" ]]; then
    KCM_INC_FLAGS+=(-I"${SYSROOT}/usr/include/KF6/KConfigGui")
fi

KCM_LIBS=(
    "${SYS_LIBDIR}/libKF6KCMUtils.so.6"
)
if [[ -e "${SYS_LIBDIR}/libKF6KCMUtilsCore.so.6" ]]; then
    KCM_LIBS+=("${SYS_LIBDIR}/libKF6KCMUtilsCore.so.6")
fi
KCM_LIBS+=(
    "${SYS_LIBDIR}/libKF6GlobalAccel.so.6"
    "${SYS_LIBDIR}/libKF6ConfigCore.so.6"
    "${SYS_LIBDIR}/libKF6CoreAddons.so.6"
    "${SYS_LIBDIR}/libQt6DBus.so.6"
    "${SYS_LIBDIR}/libQt6Widgets.so.6"
    "${SYS_LIBDIR}/libQt6Gui.so.6"
    "${SYS_LIBDIR}/libQt6Core.so.6"
)

compile_kcm_object() {
    start_job g++ "${PLUGIN_CXXFLAGS[@]}" "${KCM_INC_FLAGS[@]}" -c "$1" -o "${BUILD_DIR}/$(basename "$1" .cpp).o"
}

echo "Running moc for KCM plugins..."
"${MOC}" "${KCM_INC_FLAGS[@]}" "${SRC_DIR}/kcm/overviewsettingswidget.h" -o "${BUILD_DIR}/moc_overviewsettingswidget.cpp"
"${MOC}" "${KCM_INC_FLAGS[@]}" "${SRC_DIR}/kcm/kcm_plasmaplus.cpp" -o "${BUILD_DIR}/kcm_plasmaplus.moc"
"${MOC}" "${KCM_INC_FLAGS[@]}" "${SRC_DIR}/kcm/kwin_plasmaplus_config.cpp" -o "${BUILD_DIR}/kwin_plasmaplus_config.moc"

echo "Compiling ${KCM_SO} and ${EFFECT_CFG_SO}..."
compile_kcm_object "${SRC_DIR}/kcm/overviewsettingswidget.cpp"
compile_kcm_object "${SRC_DIR}/kcm/kcm_plasmaplus.cpp"
compile_kcm_object "${BUILD_DIR}/moc_overviewsettingswidget.cpp"
compile_kcm_object "${SRC_DIR}/kcm/kwin_plasmaplus_config.cpp"
wait_for_jobs

g++ -shared \
    "${BUILD_DIR}/overviewsettingswidget.o" \
    "${BUILD_DIR}/kcm_plasmaplus.o" \
    "${BUILD_DIR}/moc_overviewsettingswidget.o" \
    "${KCM_LIBS[@]}" \
    -o "${BIN_STAGE}/${KCM_SO}"
g++ -shared "${BUILD_DIR}/kwin_plasmaplus_config.o" "${KCM_LIBS[@]}" -o "${BIN_STAGE}/${EFFECT_CFG_SO}"

g++ -shared "${QML_OBJECTS[@]}" \
    "${SYS_LIBDIR}/libKF6CoreAddons.so.6" \
    "${SYS_LIBDIR}/libKF6ConfigCore.so.6" \
    "${SYS_LIBDIR}/libQt6Qml.so.6" \
    "${SYS_LIBDIR}/libQt6DBus.so.6" \
    "${SYS_LIBDIR}/libQt6Gui.so.6" \
    "${SYS_LIBDIR}/libQt6Core.so.6" \
    -o "${BIN_STAGE}/qml/${QML_MODULE_REL_DIR}/${QML_PLUGIN_SO}"

if [[ "${RUN_TESTS}" -eq 1 ]]; then
    echo "Running unit tests..."
    g++ "${TEST_OBJECTS[@]}" "${TEST_LIBS[@]}" -o "${BUILD_DIR}/applistmodel_test"
    "${BUILD_DIR}/applistmodel_test"
fi

clean_pkg_version() {
    local ver="$1"
    ver="${ver#*:}"
    ver="${ver%%-*}"
    ver="${ver%%+*}"
    ver="${ver%%~*}"
    printf '%s' "${ver}"
}

detect_qt_version() {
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
    local moc_out=""
    moc_out="$("${MOC}" -v 2>/dev/null || true)"
    if [[ "${moc_out}" =~ ([0-9]+\.[0-9]+(\.[0-9]+)?) ]]; then
        printf '%s' "${BASH_REMATCH[1]}"
        return 0
    fi
    printf 'unknown'
}

detect_distro_id() {
    if [[ -f "/etc/os-release" ]]; then
        # shellcheck source=/dev/null
        (
            . /etc/os-release
            printf '%s' "${ID:-unknown}"
        )
        return 0
    fi
    printf 'unknown'
}

BUILT_KWIN_ABI="universal-declarative"
BUILT_QT_VERSION="$(detect_qt_version)"
BUILT_DISTRO_ID="$(detect_distro_id)"

printf 'BUILT_KWIN_ABI="%s"\nBUILT_QT_VERSION="%s"\nBUILT_DISTRO_ID="%s"\n' \
    "${BUILT_KWIN_ABI}" \
    "${BUILT_QT_VERSION}" \
    "${BUILT_DISTRO_ID}" > "${BIN_STAGE}/BUILD_INFO.env"

echo "Staging release package contents..."
cp "${SCRIPT_DIR}/brand.env" "${BIN_STAGE}/brand.env"
cp "${ROOT_DIR}/qml/qmldir" "${BIN_STAGE}/qml/${QML_MODULE_REL_DIR}/qmldir"
cp "${SRC_DIR}/metadata.json" "${BIN_STAGE}/effect/metadata.json"
cp "${ROOT_DIR}/qml/"*.qml "${BIN_STAGE}/effect/contents/ui/"
# Main.qml was renamed to OverviewScene.qml; ignore a leftover copy in older checkouts
rm -f "${BIN_STAGE}/effect/contents/ui/Main.qml"
cp "${ROOT_DIR}/plasmoid/${PLASMOID_ID}/metadata.json" "${BIN_STAGE}/plasmoid/metadata.json"
cp "${ROOT_DIR}/plasmoid/${PLASMOID_ID}/contents/ui/main.qml" "${BIN_STAGE}/plasmoid/contents/ui/main.qml"
cp "${SCRIPT_DIR}/uninstall.sh" "${BIN_STAGE}/uninstall.sh"
chmod 755 "${BIN_STAGE}/uninstall.sh"

cat > "${BIN_STAGE}/${APP_CMD_NAME}.sh" << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=brand.env
source "${SCRIPT_DIR}/brand.env"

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

if [[ ":${QT_PLUGIN_PATH:-}:" != *":${USER_QT_PLUGINS}:"* ]]; then
    if [[ -n "${QT_PLUGIN_PATH:-}" ]]; then
        export QT_PLUGIN_PATH="${USER_QT_PLUGINS}:${QT_PLUGIN_PATH}"
    else
        export QT_PLUGIN_PATH="${USER_QT_PLUGINS}"
    fi
fi

exec systemsettings "${KCM_ID}" "$@"
EOF
chmod 755 "${BIN_STAGE}/${APP_CMD_NAME}.sh"

cp "${SCRIPT_DIR}/install.sh" "${PKG_STAGE}/install.sh"
chmod 755 "${PKG_STAGE}/install.sh"
cp "${ROOT_DIR}/LICENSE" "${PKG_STAGE}/LICENSE"
cp "${ROOT_DIR}/README.md" "${PKG_STAGE}/README.md"
cp "${ROOT_DIR}/INSTALLATION.md" "${PKG_STAGE}/INSTALLATION.md"

echo "Creating release archive ${ARCHIVE_OUT_NAME}.tar.gz..."
(
    cd "${STAGE_ROOT}"
    tar -czf "${ROOT_DIR}/${ARCHIVE_OUT_NAME}.tar.gz" "${ARCHIVE_OUT_NAME}"
)
(
    cd "${ROOT_DIR}"
    sha256sum "${ARCHIVE_OUT_NAME}.tar.gz" > "${ARCHIVE_OUT_NAME}.tar.gz.sha256"
)

echo "Release package built successfully:"
echo "  ${ROOT_DIR}/${ARCHIVE_OUT_NAME}.tar.gz"
echo "  ${ROOT_DIR}/${ARCHIVE_OUT_NAME}.tar.gz.sha256"
