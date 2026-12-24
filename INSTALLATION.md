# Installation Guide

**Plasma Plus Extension** runs inside `kwin_wayland` on KDE Plasma 6 as a declarative `SceneEffect` backed by a pure Qt 6 / KF6 QML extension plugin (`org.plasmaplus.private`), and installs cleanly into user-space (`~/.local/`) without overwriting system files.

---

## 1. Runtime Dependencies

`./install.sh` automatically verifies and installs missing runtime dependencies via your distribution's package manager:

- **openSUSE (Tumbleweed / Leap 16.1):** `kwin6`, `plasma6-workspace`, `libQt6Quick6`, `qt6-declarative-imports`, `kf6-kirigami-imports`, `kf6-kcmutils`, `qt6-tools-qdbus` (`zypper`)
- **Debian 13 / Kubuntu 26.04+:** `kwin-wayland`, `plasma-workspace`, `libqt6quick6`, `qml6-module-qtquick-effects`, `qml6-module-org-kde-kirigami`, `libkf6kcmutils6`, `qdbus-qt6` (`apt-get`)
- **Fedora:** `kwin-wayland`, `plasma-workspace`, `qt6-qtdeclarative`, `kf6-kcmutils`, `qt6-qttools` (`dnf`)
- **Arch Linux (and derivatives):** `kwin`, `plasma-workspace`, `qt6-declarative`, `kcmutils`, `qt6-tools` (`pacman`)

On unlisted KDE Plasma 6 distributions, ensure the equivalent KWin 6, Plasma 6, Qt 6 Quick, KF6 KCMUtils, and `qdbus6` packages are installed, then pass `--skip-deps` to `./install.sh`.

> **Universal Binary Compatibility:** Because the engine uses KWin's declarative `SceneEffect` QML API instead of linking against `libkwin`, the **single universal archive** (`plasma-plus-extension-linux-x86_64.tar.gz`, built against Qt 6.8) works across KWin 6.3–6.8+ distributions and survives KWin updates without recompiling. `./install.sh` only checks that your host Qt 6 `major.minor` version is at least the package's build Qt version (`BUILT_QT_VERSION <= HOST_QT_VERSION`; pass `--ignore-qt-version` only if you intentionally want to override this check).

---

## A. Prebuilt Universal Release Package

1. Download `plasma-plus-extension-linux-x86_64.tar.gz` and `plasma-plus-extension-linux-x86_64.tar.gz.sha256` from [GitHub Releases](../../releases).

2. Verify and extract the downloaded archive:

```bash
sha256sum -c plasma-plus-extension-linux-x86_64.tar.gz.sha256
tar -xzf plasma-plus-extension-linux-x86_64.tar.gz
cd plasma-plus-extension-linux-x86_64
```

3. Run the user-space installer:

```bash
./install.sh
```

*(On unlisted Plasma 6 distributions, run `./install.sh --skip-deps`.)*

4. **Log out and log back in** once so `kwin_wayland` picks up `QT_PLUGIN_PATH` and `QML_IMPORT_PATH` from `~/.config/environment.d/90-plasmaplus-plugins.conf` and `~/.config/plasma-workspace/env/90-plasmaplus-plugins.sh` and loads `org.plasmaplus.private` (if upgrading an existing install, `./install.sh` also updates these paths in `systemd --user`/D-Bus, but the new version is only loaded after you log in again).

---

## B. Build from Source

Building from source requires **only pure Qt 6 and KF6 development headers** — no `kwin-dev` or `kdecoration-dev` headers are needed.

1. Clone the repository:

```bash
git clone https://github.com/wamuufan/plasma-extension.git
cd plasma-extension
```

2. Install the Qt 6 / KF6 development headers for your distribution:

- **openSUSE (Tumbleweed / Leap 16.1):**
```bash
sudo zypper install -y \
  gcc-c++ qt6-base-devel qt6-declarative-devel qt6-quick-devel \
  kf6-kcoreaddons-devel kf6-kconfig-devel kf6-kglobalaccel-devel \
  kf6-ki18n-devel kf6-kcmutils-devel kf6-kconfigwidgets-devel
```
*(On openSUSE, if Qt6/KF6 development headers are not installed system-wide, `./scripts/build.sh` automatically bootstraps a rootless sysroot under `~/.cache/plasma-plus-extension/sysroot`.)*

- **Debian 13 / Kubuntu 26.04+:**
```bash
sudo apt-get update && sudo apt-get install -y \
  g++ qt6-base-dev qt6-base-dev-tools qt6-declarative-dev \
  libkf6coreaddons-dev libkf6config-dev libkf6globalaccel-dev \
  libkf6i18n-dev libkf6kcmutils-dev libkf6configwidgets-dev
```

- **Arch Linux:**
```bash
sudo pacman -S --needed \
  gcc qt6-base qt6-declarative kcoreaddons kconfig kglobalaccel \
  ki18n kcmutils kconfigwidgets
```

3. Build the standalone universal release archive:

```bash
./scripts/build.sh               # add --with-tests to run the unit tests as well
```

4. Extract and install from the generated archive:

```bash
tar -xzf plasma-plus-extension-linux-x86_64.tar.gz
cd plasma-plus-extension-linux-x86_64
./install.sh
```

5. **Log out and log back in** once so `kwin_wayland` loads the newly installed QML module and plugins.

---

## Configure & Uninstall

- **Configure:** Open **System Settings → Window Management → Plasma Plus**, or launch it directly from a terminal with:
  ```bash
  plasmaplus-settings
  ```
  The `plasmaplus` effect is already enabled upon installation and active after relogin (`Meta+W`, `Meta+A`, and touchpad gestures). Optionally click **Apply Recommended Setup** to bind standalone `Meta` and disable conflicting stock KWin effects (a snapshot of `kwinrc` and `kglobalshortcutsrc` is saved to `~/.local/share/plasma-plus-extension/backup/`). **Restore Backed-Up KDE Defaults** turns the effect off and puts back only the effect and shortcut settings that were changed; everything else you configured since is kept.
- **Uninstall:** Run the installed uninstaller at any time:
  ```bash
  ~/.local/bin/PlasmaPlus/uninstall.sh
  ```
  The uninstaller unloads the KWin effect, offers to restore the KDE settings that Plasma Plus changed, removes all installed QML module/KCM/effect/plasmoid files, cleans up environment configs, and optionally removes local layout and cache data.
