# Architecture, KWin 6 Notes & Implementation Lessons

## Target Environment

- **Universal Single-Archive Support (KWin 6.3–6.8+, Qt 6.8+):**
  - Built once on `debian:trixie` (`Qt 6.8`) with zero `libkwin` linkage.
  - Verified un-recompiled across **KWin 6.3.6** (Debian 13), **KWin 6.6.4** (openSUSE Leap 16.1), **KWin 6.6.7** (Ubuntu 26.04), and **KWin 6.8.3+** (openSUSE Tumbleweed).
- **Primary Development Environment:** openSUSE Tumbleweed (`kwin_wayland` 6.8+, Plasma 6.8+, Qt 6.12+, KF6 6.32+)
- **Install Scope:** 100% rootless user-space:
  - `~/.local/lib64/qt6/qml/org/plasmaplus/private/libplasmaplusplugin.so` + `qmldir` (or `~/.local/lib/qt6/qml/...` on Debian/Ubuntu/Arch)
  - `~/.local/lib64/qt6/plugins/plasma/kcms/systemsettings_qwidgets/kcm_plasmaplus.so`
  - `~/.local/lib64/qt6/plugins/kwin/effects/configs/kwin_plasmaplus_config.so`
  - `~/.local/share/kwin/effects/plasmaplus/` (`metadata.json`, `contents/ui/*.qml`)
  - `~/.local/share/plasma/plasmoids/org.plasmaplus.apps/`
  - `~/.config/environment.d/90-plasmaplus-plugins.conf` and `~/.config/plasma-workspace/env/90-plasmaplus-plugins.sh` (generated dynamically by `scripts/install.sh` using `$HOME` so `QT_PLUGIN_PATH` and `QML_IMPORT_PATH` are set both for `systemd --user` and on every `startplasma-wayland` login, even across quick logout/login when `systemd --user` lingers). They contain only our own directories: Qt adds its built-in paths itself, and exporting the system Qt 6 paths breaks Qt 5 and self-bundled Qt programs
  - `~/.local/bin/PlasmaPlus/` + `~/.local/bin/plasmaplus-settings`

## Declarative SceneEffect Architecture

- **KWin Declarative Script Effect (`src/metadata.json` + `qml/main.qml`):**
  - `src/metadata.json` declares `"X-Plasma-API": "declarativescript"` with `"X-Plasma-MainScript": "ui/main.qml"` and `"X-KDE-ConfigModule": "kwin_plasmaplus_config"`.
  - `qml/main.qml` instantiates `KWinComponents.SceneEffect`, `OverviewController` (from `org.plasmaplus.private 1.0`), `KWinComponents.ShortcutHandler` (`PlasmaPlusToggle`, `PlasmaPlusApps`), an `Instantiator` managing up to 8 `KWinComponents.SwipeGestureHandler` instances (3 & 4 fingers × Up/Down/Left/Right), and `delegate: OverviewScene { ... }` bound to `KWinComponents.SceneView.screen`.
- **Scene files:** `OverviewScene.qml` is created per screen. `PrimaryLayer.qml` and everything inside it sits behind a `Loader` and exists only on the primary screen.
- **App scanning:** `.desktop` files are scanned on a worker thread after startup. Dock and menu edits only refresh the hidden-app sets. `OverviewController` must apply the grid settings before the first `AppListModel::reload()`.
- **Disk writes:** the App Grid layout (`appgrid-layout.json`) and usage statistics (`usage.json`) are written by a single worker thread, because `QSaveFile` waits for the disk. `flushPendingWrites()` waits for it and is called before the layout is read again.
- **Model resets:** rows of `AppListModel` are indices into `m_allApps`. Change both inside one `beginResetModel()`/`endResetModel()` pair, or a view can read past the end.
- **Created on demand:** only what the opening animation shows is built at once. Other App Grid pages, windows of distant desktops, the folder popup and the desktop name editor follow later or when needed. Keep it that way: the time to create items is the visible stall when the scene opens.
- **Search:** `SearchModel` groups applications, windows, settings pages, actions, a calculation, files, commands and a web search. Files come over D-Bus from `org.kde.runners.baloo` (KRunner protocol), so no runner is loaded into KWin. Rows are appended when the answer arrives.
- **Virtual desktops:** added, removed and renamed through KWin's `/VirtualDesktopManager` D-Bus interface with asynchronous calls. An item can therefore ask for the removal of the desktop it belongs to. `balanceDesktops()` in `main.qml` implements dynamic desktops, one change at a time, and waits 10 s after start so that session restore finds its desktops.
- **Pinning:** `setAppPinned()` changes the task manager's launchers with a `plasmashell` script (`evaluateScript`).
- **Updates:** raise `kSceneApiVersion` and the number in `main.qml` when the scene files need a newer plugin. KWin may load new scene files while the old plugin is still in memory; the effect then stays closed until the next login.
- **App launching:** launched processes are moved from KWin's cgroup into their own `app-*.scope` (systemd `StartTransientUnit`), so a compositor restart does not stop them.
- **Pure Qt6/KF6 QML Plugin (`libplasmaplusplugin.so`):**
  - `src/qmlplugin.cpp` registers `OverviewController` and `AppListModel` under `org.plasmaplus.private 1.0`.
  - Built with `-DQT_NO_VERSION_TAGGING` and zero `libkwin` / `kwin-dev` dependencies so a single `Qt 6.8` build runs across all `Qt 6.8–6.12+` and `KWin 6.3–6.8+` distributions.

## Settings UI & Quick Setup

- **Screen edges:** `X-KWin-Border-Activate` in `src/metadata.json` lists the effect on KDE's Screen Edges and Touchscreen pages. KDE only stores the choice (`BorderActivate` / `TouchBorderActivate` in `[Effect-plasmaplus]`, integer lists in `ElectricBorder` order) and emits `/KWin org.kde.KWin.reloadConfig`; the controller reads it and `qml/main.qml` registers `KWinComponents.ScreenEdgeHandler`s. App Grid edges are ours (`AppGridBorderActivate`). The eight pointer edges are in `kEdgeFields`.
- **One schema:** `src/overviewconfig.h` lists every option once (`kIntFields`, `kDoubleFields`, `kBoolFields`) with its key and range. To add an option: add the struct member and its table entry, add a row in `overviewsettingswidget.cpp`, and read it in QML as `container.opt.<Key>`. `verify-kwin-runtime.sh` fails if an option has no row in the settings page.

- **System Settings KCM:** `kcm_plasmaplus.so` (`~/.local/lib64/qt6/plugins/plasma/kcms/systemsettings_qwidgets/`) embeds `OverviewSettingsWidget`, reads/writes `kwinrc` group `[Effect-plasmaplus]` via `src/overviewconfig.h`, emits session D-Bus signal `/PlasmaPlus` `org.plasmaplus.Config.ReloadRequested` (reloading `OverviewController` live), and calls `org.kde.KWin` `/Effects` `reconfigureEffect("plasmaplus")`.
- **Desktop Effects Gear Redirector:** `kwin_plasmaplus_config.so` (`~/.local/lib64/qt6/plugins/kwin/effects/configs/`, referenced via `X-KDE-ConfigModule` in `src/metadata.json`) launches `systemsettings kcm_plasmaplus` on first show / button click and closes its hosting `QDialog` if embedded in one.
- **One-Click Backup & Restore:** Quick Setup backs up `kwinrc` and `kglobalshortcutsrc` to `~/.local/share/plasma-plus-extension/backup/` before enabling `plasmaplus` and binding `Meta` / `Meta+A`. Restore and `uninstall.sh` read only our own keys from that snapshot and never copy whole files back. A used snapshot is renamed to `*.restored`.

## Build System & Rootless Sysroot

`scripts/build.sh` reads centralized identifiers from `scripts/brand.env` and supports two build modes automatically:

1. **System Headers Mode:** When system Qt6/KF6 headers (`QtCore`, `KF6/KCMUtils`, `KF6/KConfigWidgets`, `moc`) are installed, `scripts/build.sh` compiles directly against system headers.
2. **Rootless Sysroot Fallback:** When Qt6/KF6 devel headers are absent on openSUSE, `ensure_sysroot()` downloads the pure Qt6/KF6 devel RPMs into `~/.cache/plasma-plus-extension/rpm-cache` via `zypper --pkg-cache-dir ... download` and extracts them into `~/.cache/plasma-plus-extension/sysroot` using `rpm2cpio | cpio -idmu`.

The build outputs `plasma-plus-extension-linux-x86_64.tar.gz` and `plasma-plus-extension-linux-x86_64.tar.gz.sha256` at the repository root.

## Verified KWin 6 Implementation Lessons

1. **Non-Item Parent in `SceneEffect`:** `KWinComponents.SceneEffect` is a `QObject` (not a `QQuickItem`), so `Repeater` + `Loader` cannot be parented to it. Use `Instantiator` from `QtQml` with a filtered `model` array and `KWinComponents.SwipeGestureHandler` as the `delegate`.
2. **Declarative Effect ID Matching:** The KWin package directory (`~/.local/share/kwin/effects/plasmaplus/`) and `metadata.json` `"KPlugin.Id": "plasmaplus"` match `plasmaplusEnabled=true` in `kwinrc`.
3. **ExpoCell Coordinate Invariance (`T^-1 * T = I`):**
   - `ExpoCell::updateContentItemGeometry()` maps `boundingRect()` to `contentItem->parentItem()` and interpolates `(naturalX, naturalY)` in that parent's coordinate space.
   - Parenting `WindowHeapDelegate.contentItemParent` to a full-screen `primaryWindowsLayer` eliminates bottom-right exit drift.
   - Placing *both* `overviewStage` (`primaryHeap`) and `primaryWindowsLayer` inside the *same* `overviewContentGroup` cancels out `overviewContentGroup`'s GPU `Scale`/`Translate` transform inside `mapRectToItem()`, preventing windows from getting stuck shrunk when returning from App Grid to Overview.
4. **3-Finger Zoom Conflict:** KWin's built-in `zoom` effect listens to 3-finger pinch and misfires on Synaptics touchpads during 3-finger vertical swipes. Keep `zoomEnabled=false` and `overviewEnabled=false` in `kwinrc`.
5. **Qt 6 Grouped Property Rule:** Never combine `font: Kirigami.Theme.smallFont` with `font.bold: true` on the same `Text` item; assign `font.family`, `font.pointSize`, and `font.bold` individually.
6. **Passing Context to Child Files:** `Child { container: container }` binds the property to itself. Use a name the child does not have (`sceneRoot`, `layerRoot`, `gridRoot`).
7. **Editing the Search Text:** Change `controller.searchText`, never `searchInput.text`. An assignment breaks the binding and does not emit `textEdited`.

## Resolved Architecture Notes

- **Real System Dock in Overview:** Shown with `WindowFilterModel.Dock` + `WindowThumbnail`, including Dodge Windows / Auto-Hide panels. `plasmashell` gets no input while a `SceneEffect` is active (KWin limitation).
- **Panel Clicks:** `SystemPanels.qml` -> `OverviewController::requestPanelClick()` closes the scene with a short animation and connects to KWin's own EIS interface (`/org/kde/KWin/EIS/RemoteDesktop`) meanwhile. A hidden panel (Auto-Hide or Dodge Windows) is brought back at once with an emulated touch swipe from its edge, because KWin ignores the pointer at panel edges while a full-screen effect is active; its thumbnail stays in place until the scene is gone, so the panel does not slide out and in again. This is skipped if the edge has an action on KDE's Touchscreen page. When the scene is gone, `main.qml` reveals a still hidden panel with the pointer, checks with `Workspace.windowAt()` that the panel really is the topmost window at that point, and `PanelClicker` sends the click. `libei.so.1` is loaded at run time and the connection is closed right after the click. The click area in `SystemPanels.qml` stays at the panel's final position while a hidden panel's thumbnail slides in; otherwise a click right after opening would miss it. A panel covered by a full-screen or keep-above window cannot be clicked this way.
- **Our Own Panel Widget:** Clicks on `org.plasmaplus.apps` do not take that detour. `locateAppsButtons()` asks plasmashell for the widget's geometry (asynchronously) each time the scene opens, and `requestPanelClick()` then switches between Overview and App Grid inside the scene. Without an answer, or with two panels on the same edge, the click is repeated on the real panel as usual.
- **1D / 2D Virtual Desktop Grid Sync:** Resolved with full multi-row (`Rows > 1`) KWin virtual desktop synchronization and live adjacent workspace side peeks.
- **App Grid Touchpad Scroll & Layout Persistence:** Resolved with horizontal/vertical axis handling, app folders, and persistent JSON layout storage under `~/.local/share/plasma-plus-extension/appgrid-layout.json`.
