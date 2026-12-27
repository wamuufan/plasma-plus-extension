#pragma once

namespace PlasmaPlusBrand
{

inline constexpr char kProjectSlug[] = "plasma-plus-extension";
inline constexpr char kDisplayName[] = "Plasma Plus";
inline constexpr char kEffectId[] = "plasmaplus";
inline constexpr char kEffectEnabledKey[] = "plasmaplusEnabled";
inline constexpr char kEffectConfigGroup[] = "Effect-plasmaplus";
inline constexpr char kKcmId[] = "kcm_plasmaplus";
inline constexpr char kEffectConfigPluginId[] = "kwin_plasmaplus_config";
inline constexpr char kShortcutToggle[] = "PlasmaPlusToggle";
inline constexpr char kShortcutToggleText[] = "Toggle Plasma Plus Overview";
inline constexpr char kShortcutApps[] = "PlasmaPlusApps";
inline constexpr char kShortcutAppsText[] = "Toggle Plasma Plus App Grid";
inline constexpr const char kModifierOnlyMetaCommand[] =
    "org.kde.kglobalaccel,/component/kwin,org.kde.kglobalaccel.Component,invokeShortcut,PlasmaPlusToggle";
inline constexpr char kDataSubdir[] = "/.local/share/plasma-plus-extension";
inline constexpr char kLayoutRelPath[] = "/.local/share/plasma-plus-extension/appgrid-layout.json";
inline constexpr char kUsageRelPath[] = "/.local/share/plasma-plus-extension/usage.json";
inline constexpr char kBackupRelDir[] = "/.local/share/plasma-plus-extension/backup";
inline constexpr char kPlasmoidId[] = "org.plasmaplus.apps";
inline constexpr char kQmlModuleUri[] = "org.plasmaplus.private";

} // namespace PlasmaPlusBrand
