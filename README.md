# Plasma Plus Extension

A native, rootless KWin `SceneEffect` (`declarativescript`) powered by a pure Qt 6 / KF6 QML extension plugin (`org.plasmaplus.private`), System Settings KCM, and companion Plasma 6 dock widget that delivers a unified Activities Overview and paginated App Grid for KDE Plasma 6 Wayland.

## Features

- **Single-Scene Native GPU Compositing:** Runs directly inside `kwin_wayland` via KWin `SceneEffect` — zero window handoff flashes, zero `libkwin` ABI lock-in, and automatic survival across KWin minor updates.
- **Fluid Overview & App Grid Choreography:**
  - `Meta` (1×): Smoothly zooms open windows into Overview; `Meta` again returns to Desktop.
  - `Meta` (rapid 2×): Morphs within the same GPU scene into a paginated App Grid (active workspace scales upward while the App Grid rises from below).
  - `Meta+A` or the Dock App Grid button: Opens the App Grid directly; `Esc` returns straight to Desktop when opened directly, or back to Overview when entered from Overview.
  - Type anywhere to filter applications immediately (`↑`/`↓` + `Enter`).
- **Live 1D / 2D KWin Virtual Desktop Grid Sync:**
  - Live left/right adjacent workspace side peeks using `WindowHeap` layout, plus full multi-row (`Rows > 1`) KWin virtual desktop grid synchronization.
  - Drag windows onto side peeks or any workspace strip thumbnail, with smooth carousel transitions on desktop switch.
- **Real System Dock & Top Bar:**
  - Displays the real Plasma top bar and dock in Overview (even with Dodge Windows / Auto-Hide enabled).
  - Click any panel component (left, middle or right button): Overview closes and the click is repeated on the real panel, so launchers, tray icons and menus open normally. Auto-hidden panels are revealed first. Needs KWin's EIS support and `libei`, both standard on current distributions; without them a click only leaves Overview.
- **Multi-Monitor & Fractional Scaling Support:**
  - Properly aligns primary/secondary displays and fractional scale factors without coordinate drift.
- **Bilingual Locale-Aware Search & App Folders:**
  - Search across localized and English desktop entry names, group apps into custom folders, and persist custom App Grid layouts under `~/.local/share/plasma-plus-extension/`.
- **Search for More Than Applications:**
  - Also finds open windows, System Settings pages, application actions ("New Private Window"), files (through KDE's file index, in a separate process) and calculations; commands and a web search can be turned on.
  - Ranks by how well the name matches and how often you use an application, ignores accents, and forgives one typing mistake.
- **GNOME-Style Workflow:**
  - Optional dynamic desktops: always one empty desktop at the end, none in between.
  - Add, remove and rename desktops in the thumbnail strip; drop a window on **+** to give it a new desktop.
  - Optional look with every desktop as a rounded card with its wallpaper.
  - Running applications are marked in the App Grid, and clicking one switches to its window (Ctrl+click or middle click starts another).
- **Keyboard and Menus:**
  - Arrow keys select windows, applications and folder contents; `Enter` opens, `Delete` closes a window, `Page Up`/`Page Down` turn pages or switch desktops.
  - Right-click menus for windows (keep above, move to desktop or screen, close) and applications (actions, pin to the task manager, folders, hide).
- **Everything Adjustable (`plasmaplus-settings`):**
  - Presets (GNOME Style, Minimal, Fast and Light) and export/import of all settings.
  - Over 120 options under **System Settings → Window Management → Plasma Plus**: windows, virtual desktops, App Grid, folders, search, panels, keyboard, touchpad and appearance.
  - Search across all options, per-option reset, and rarely needed options tucked behind **Show advanced options**.
  - **Set Up Automatically** applies recommended KWin and shortcut settings; **Turn Off and Undo Setup** reverts exactly those and nothing else.
- **Screen Edges and Hot Corners:** Choose "Plasma Plus" for any corner or edge on KDE's own Screen Edges page, or pick Overview or App Grid per corner in the Plasma Plus settings. The same corner closes it again.
- **3- & 4-Finger Touchpad Gesture Engine:** Configurable 8-slot touchpad swipe actions (`Desktop ↔ Overview ↔ App Grid`, desktop switching) via `KWinComponents.SwipeGestureHandler` with anti-overshoot cooldown.
- **Companion Dock Widget (`org.plasmaplus.apps`):** Crisp vector 3×3 App Grid launcher widget for the Plasma panel/dock.

## Project Layout

```text
plasma-extension/
├── .github/workflows/release.yml     # Single universal archive build + multi-distro verification
├── docs/ARCHITECTURE_AND_NOTES.md    # Declarative SceneEffect architecture & implementation lessons
├── plasmoid/org.plasmaplus.apps/     # Plasma 6 dock App Grid widget
├── qml/
│   ├── main.qml                      # KWin SceneEffect entry point (shortcuts, gestures, SceneView)
│   ├── OverviewScene.qml             # Per-screen scene: background, palette, input, secondary screens
│   ├── SecondaryLayer.qml            # Windows on all other screens
│   ├── SceneMenu.qml                 # Right-click menu
│   ├── OverviewWindow.qml            # One window in the overview
│   ├── WallpaperCard.qml             # Desktop wallpaper of the GNOME-style look
│   ├── PrimaryLayer.qml              # Primary screen only (loaded on demand): lays out the parts below
│   ├── SearchPill.qml                # Search field
│   ├── SearchResultsPanel.qml        # Search results
│   ├── WorkspaceStrip.qml            # Virtual desktop thumbnails
│   ├── WindowCarousel.qml            # Window heaps of all desktops
│   ├── AppGrid.qml                   # App Grid paging and drag-and-drop
│   ├── FolderPopup.qml               # Open folder
│   ├── FolderPreview.qml             # Folder icon
│   ├── SystemPanels.qml              # Real Plasma panels and dock
│   └── qmldir                          # org.plasmaplus.private QML module descriptor
├── scripts/
│   ├── brand.env                     # Centralized branding & plugin IDs
│   ├── build.sh                      # Builds pure Qt6/KF6 plugins & universal release tarball
│   ├── install.sh                    # Rootless user-space installer (shipped at archive root)
│   └── uninstall.sh                  # Interactive uninstaller with backup restore
├── src/                              # Pure Qt6/KF6 QML plugin & KCM plugins (zero kwin-dev dependency)
│   ├── brand.h                       # C++ branding constants
│   ├── metadata.json                 # KWin declarativescript effect metadata
│   ├── overviewconfig.h              # Shared [Effect-plasmaplus] config schema
│   ├── overviewcontroller.h/.cpp     # QML-exposed state & gesture controller
│   ├── panelclicker.h/.cpp           # Repeats panel clicks through KWin's EIS input interface
│   ├── searchmodel.h/.cpp            # Search results of all kinds
│   ├── calculator.h/.cpp             # Arithmetic in the search field
│   ├── applistmodel.h/.cpp           # Locale-aware application & folder model
│   ├── qmlplugin.cpp                 # QQmlExtensionPlugin (org.plasmaplus.private 1.0)
│   └── kcm/
│       ├── overviewsettingswidget.h/.cpp
│       ├── kcm_plasmaplus.cpp/.json
│       └── kwin_plasmaplus_config.cpp/.json
├── tests/applistmodel_test.cpp       # App Grid model unit tests (./scripts/build.sh --with-tests)
├── INSTALLATION.md
├── LICENSE
└── README.md
```

## Installation

Download the **single universal release archive** (`plasma-plus-extension-linux-x86_64.tar.gz`) from [GitHub Releases](../../releases) — no compilers or `-devel` packages required. It works across KDE Plasma 6.3–6.8+ distributions (Debian 13, openSUSE Leap 16.1, Kubuntu 26.04+, Arch Linux, Fedora, and openSUSE Tumbleweed) and survives KWin updates automatically.

`./install.sh` adds its own user directories to `QT_PLUGIN_PATH` and `QML_IMPORT_PATH` via both `~/.config/environment.d/90-plasmaplus-plugins.conf` and `~/.config/plasma-workspace/env/90-plasmaplus-plugins.sh`. See [INSTALLATION.md](INSTALLATION.md) for quick install steps, source build instructions, configuration, and uninstallation.

## License

Licensed under the [BSD 2-Clause License](LICENSE).
