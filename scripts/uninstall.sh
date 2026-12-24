#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

APP_SLUG="plasma-plus-extension"
APP_DISPLAY_NAME="Plasma Plus"
APP_INSTALL_DIR_NAME="PlasmaPlus"
APP_CMD_NAME="plasmaplus-settings"
EFFECT_ID="plasmaplus"
QML_MODULE_REL_DIR="org/plasmaplus/private"
QML_PLUGIN_SO="libplasmaplusplugin.so"
KCM_SO="kcm_plasmaplus.so"
EFFECT_CFG_SO="kwin_plasmaplus_config.so"
PLASMOID_ID="org.plasmaplus.apps"
ENV_CONF_NAME="90-plasmaplus-plugins.conf"
PLASMA_ENV_SH_NAME="90-plasmaplus-plugins.sh"

if [[ -f "${SCRIPT_DIR}/brand.env" ]]; then
    # shellcheck source=brand.env
    source "${SCRIPT_DIR}/brand.env"
fi

call_kwin_dbus() {
    local obj_path="$1"
    local method="$2"
    local arg="${3:-}"
    local qdbus_bin=""
    local cand=""
    for cand in qdbus6 qdbus-qt6 qdbus; do
        if command -v "${cand}" >/dev/null 2>&1; then
            qdbus_bin="${cand}"
            break
        fi
    done
    if [[ -n "${qdbus_bin}" ]]; then
        if [[ -n "${arg}" ]]; then
            "${qdbus_bin}" org.kde.KWin "${obj_path}" "${method}" "${arg}" >/dev/null 2>&1 || true
        else
            "${qdbus_bin}" org.kde.KWin "${obj_path}" "${method}" >/dev/null 2>&1 || true
        fi
    elif command -v gdbus >/dev/null 2>&1; then
        if [[ -n "${arg}" ]]; then
            gdbus call --session --dest org.kde.KWin --object-path "${obj_path}" \
                --method "${method}" "${arg}" >/dev/null 2>&1 || true
        else
            gdbus call --session --dest org.kde.KWin --object-path "${obj_path}" \
                --method "${method}" >/dev/null 2>&1 || true
        fi
    elif command -v dbus-send >/dev/null 2>&1; then
        if [[ -n "${arg}" ]]; then
            dbus-send --session --type=method_call --dest=org.kde.KWin "${obj_path}" \
                "${method}" "string:${arg}" >/dev/null 2>&1 || true
        else
            dbus-send --session --type=method_call --dest=org.kde.KWin "${obj_path}" \
                "${method}" >/dev/null 2>&1 || true
        fi
    fi
}

strip_user_env_var() {
    local var_name="$1"
    local remove_a="$2"
    local remove_b="$3"
    local cur_val=""
    if command -v systemctl >/dev/null 2>&1; then
        local systemd_env=""
        systemd_env="$(systemctl --user show-environment 2>/dev/null | grep -m1 "^${var_name}=" || true)"
        if [[ -n "${systemd_env}" ]]; then
            cur_val="${systemd_env#"${var_name}"=}"
        fi
    fi
    if [[ -z "${cur_val}" ]]; then
        cur_val="${!var_name:-}"
    fi
    if [[ -z "${cur_val}" ]]; then
        return 0
    fi

    local clean_val=""
    local -a parts=()
    local part=""
    IFS=':' read -r -a parts <<< "${cur_val}"
    for part in "${parts[@]}"; do
        if [[ -z "${part}" || "${part}" == "${remove_a}" || "${part}" == "${remove_b}" ]]; then
            continue
        fi
        if [[ -n "${clean_val}" ]]; then
            clean_val="${clean_val}:${part}"
        else
            clean_val="${part}"
        fi
    done

    if [[ "${clean_val}" != "${cur_val}" ]]; then
        if [[ -n "${clean_val}" ]]; then
            if command -v systemctl >/dev/null 2>&1; then
                systemctl --user set-environment "${var_name}=${clean_val}" >/dev/null 2>&1 || true
            fi
            if command -v dbus-update-activation-environment >/dev/null 2>&1; then
                dbus-update-activation-environment --systemd "${var_name}=${clean_val}" >/dev/null 2>&1 || true
            fi
        else
            if command -v systemctl >/dev/null 2>&1; then
                systemctl --user unset-environment "${var_name}" >/dev/null 2>&1 || true
            fi
            if command -v dbus-update-activation-environment >/dev/null 2>&1; then
                dbus-update-activation-environment --systemd "${var_name}=" >/dev/null 2>&1 || true
            fi
        fi
    fi
}

# Print the raw "key=value" line of a KConfig entry; fails if the entry does not exist
kconfig_get_line() {
    [[ -f "$1" ]] || return 1
    CFG_GROUP="[$2]" CFG_KEY="$3" awk '
        /^\[/ { in_group = ($0 == ENVIRON["CFG_GROUP"]); next }
        in_group && index($0, ENVIRON["CFG_KEY"] "=") == 1 { print; found = 1; exit }
        END { exit !found }
    ' "$1"
}

# Set (or, with an empty line, delete) one KConfig entry and keep the rest of the file as it is
kconfig_put_line() {
    local file="$1" group="$2" key="$3" line="$4" tmp=""
    [[ -f "${file}" || -n "${line}" ]] || return 0
    [[ -f "${file}" ]] || : > "${file}"
    tmp="$(mktemp "${file}.tmp.XXXXXX")"
    CFG_GROUP="[${group}]" CFG_KEY="${key}" CFG_LINE="${line}" awk '
        function flush() { if (in_group && !done && ENVIRON["CFG_LINE"] != "") { print ENVIRON["CFG_LINE"]; done = 1 } }
        /^\[/ { flush(); in_group = ($0 == ENVIRON["CFG_GROUP"]); print; if (in_group) flush(); next }
        in_group && index($0, ENVIRON["CFG_KEY"] "=") == 1 { next }
        { print }
        END { if (!done && ENVIRON["CFG_LINE"] != "") { print ""; print ENVIRON["CFG_GROUP"]; print ENVIRON["CFG_LINE"] } }
    ' "${file}" > "${tmp}"
    chmod --reference="${file}" "${tmp}"
    mv -f "${tmp}" "$(readlink -f -- "${file}")"
}

restore_entry() {
    local orig="$1" live="$2" group="$3" key="$4" line=""
    line="$(kconfig_get_line "${orig}" "${group}" "${key}" || true)"
    kconfig_put_line "${live}" "${group}" "${key}" "${line}"
}

REAL_USER_HOME="$(getent passwd "$(id -u)" | cut -d: -f6 2>/dev/null || true)"
IS_LIVE_USER_SESSION=0
if [[ -n "${REAL_USER_HOME}" && "${HOME}" == "${REAL_USER_HOME}" && -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
    IS_LIVE_USER_SESSION=1
fi

if [[ "${IS_LIVE_USER_SESSION}" -eq 1 ]]; then
    echo "Unloading ${EFFECT_ID} from KWin (if active)..."
    call_kwin_dbus /Effects org.kde.kwin.Effects.unloadEffect "${EFFECT_ID}"
fi

KWINRC="${HOME}/.config/kwinrc"
SHORTCUTSRC="${HOME}/.config/kglobalshortcutsrc"

BACKUP_DIR="${HOME}/.local/share/${APP_SLUG}/backup"
if [[ -f "${BACKUP_DIR}/kwinrc.orig" || -f "${BACKUP_DIR}/kglobalshortcutsrc.orig" ]]; then
    read -r -p "Restore the KWin effects and shortcuts that Plasma Plus changed? Other settings are kept. [Y/n] " restore_reply
    restore_reply="${restore_reply:-Y}"
    if [[ "${restore_reply}" =~ ^[Yy]$ ]]; then
        if [[ -f "${BACKUP_DIR}/kwinrc.orig" ]]; then
            for effect_key in overviewEnabled windowviewEnabled zoomEnabled; do
                restore_entry "${BACKUP_DIR}/kwinrc.orig" "${KWINRC}" Plugins "${effect_key}"
            done
            restore_entry "${BACKUP_DIR}/kwinrc.orig" "${KWINRC}" ModifierOnlyShortcuts Meta
            echo "Restored stock effect settings in ${KWINRC}"
        fi
        if [[ -f "${BACKUP_DIR}/kglobalshortcutsrc.orig" ]]; then
            restore_entry "${BACKUP_DIR}/kglobalshortcutsrc.orig" "${SHORTCUTSRC}" kwin Overview
            restore_entry "${BACKUP_DIR}/kglobalshortcutsrc.orig" "${SHORTCUTSRC}" plasmashell "activate application launcher"
            restore_entry "${BACKUP_DIR}/kglobalshortcutsrc.orig" "${SHORTCUTSRC}" plasmashell "next activity"
            echo "Restored stock shortcuts in ${SHORTCUTSRC}"
        fi
    fi
fi

# Entries that only make sense while Plasma Plus is installed
kconfig_put_line "${KWINRC}" Plugins "${EFFECT_ID}Enabled" ""
if [[ "$(kconfig_get_line "${KWINRC}" ModifierOnlyShortcuts Meta || true)" == *PlasmaPlusToggle* ]]; then
    kconfig_put_line "${KWINRC}" ModifierOnlyShortcuts Meta ""
fi
kconfig_put_line "${SHORTCUTSRC}" kwin PlasmaPlusToggle ""
kconfig_put_line "${SHORTCUTSRC}" kwin PlasmaPlusApps ""
if [[ "${IS_LIVE_USER_SESSION}" -eq 1 ]]; then
    call_kwin_dbus /KWin org.kde.KWin.reconfigure
fi

for user_qt_plugins in "${HOME}/.local/lib64/qt6/plugins" "${HOME}/.local/lib/qt6/plugins"; do
    rm -f "${user_qt_plugins}/kwin/effects/plugins/plasmaplus.so"
    rm -f "${user_qt_plugins}/plasma/kcms/systemsettings_qwidgets/${KCM_SO}"
    rm -f "${user_qt_plugins}/kwin/effects/configs/${EFFECT_CFG_SO}"
    if [[ -L "${user_qt_plugins}" ]]; then
        rm -f "${user_qt_plugins}"
    fi
done

for user_qt_qml in "${HOME}/.local/lib64/qt6/qml" "${HOME}/.local/lib/qt6/qml"; do
    if [[ -d "${user_qt_qml}/org/plasmaplus" ]]; then
        rm -rf "${user_qt_qml:?}/org/plasmaplus"
        rmdir "${user_qt_qml}/org" 2>/dev/null || true
    fi
    if [[ -L "${user_qt_qml}" ]]; then
        rm -f "${user_qt_qml}"
    fi
done

rm -f "${HOME}/.config/environment.d/${ENV_CONF_NAME}"
rm -f "${HOME}/.config/plasma-workspace/env/${PLASMA_ENV_SH_NAME}"
rm -f "${HOME}/.local/bin/${APP_CMD_NAME}"

if [[ "${IS_LIVE_USER_SESSION}" -eq 1 ]]; then
    strip_user_env_var QT_PLUGIN_PATH "${HOME}/.local/lib64/qt6/plugins" "${HOME}/.local/lib/qt6/plugins"
    strip_user_env_var QML_IMPORT_PATH "${HOME}/.local/lib64/qt6/qml" "${HOME}/.local/lib/qt6/qml"
    strip_user_env_var QML2_IMPORT_PATH "${HOME}/.local/lib64/qt6/qml" "${HOME}/.local/lib/qt6/qml"
fi

EFFECT_QML_DIR="${HOME}/.local/share/kwin/effects/${EFFECT_ID}"
PLASMOID_DIR="${HOME}/.local/share/plasma/plasmoids/${PLASMOID_ID}"
INSTALL_BIN_DIR="${HOME}/.local/bin/${APP_INSTALL_DIR_NAME}"

if [[ -d "${EFFECT_QML_DIR}" ]]; then
    rm -rf "${EFFECT_QML_DIR:?}"
fi
if [[ -d "${PLASMOID_DIR}" ]]; then
    rm -rf "${PLASMOID_DIR:?}"
fi
if [[ -d "${INSTALL_BIN_DIR}" ]]; then
    rm -rf "${INSTALL_BIN_DIR:?}"
fi

DATA_DIR="${HOME}/.local/share/${APP_SLUG}"
CACHE_DIR="${HOME}/.cache/${APP_SLUG}"
if [[ -d "${DATA_DIR}" || -d "${CACHE_DIR}" ]]; then
    read -r -p "Also remove local layout, backup, and cache data (${DATA_DIR}, ${CACHE_DIR})? [y/N] " purge_reply
    purge_reply="${purge_reply:-N}"
    if [[ "${purge_reply}" =~ ^[Yy]$ ]]; then
        if [[ -d "${DATA_DIR}" ]]; then
            rm -rf "${DATA_DIR:?}"
        fi
        if [[ -d "${CACHE_DIR}" ]]; then
            rm -rf "${CACHE_DIR:?}"
        fi
    fi
fi

echo ""
echo "[SUCCESS] ${APP_DISPLAY_NAME} has been uninstalled."
echo "Log out and log back in to clear any remaining plugin handles from kwin_wayland."
