# Doom iOS Installer

A fast macOS installer for getting Doom running on a USB-connected iPhone or iPad.

Built with a clean, image-led SwiftUI layout inspired by the simplicity of FnMacInstaller: smart spacing, bold cards, and no clutter.

## What it does

- **USB install flow** – detects a connected iOS device and installs the selected Doom app over USB.
- **Fast parallel downloads** – splits downloads into multiple simultaneous byte-range chunks and merges them into one verified file.
- **FPS settings** – choose your target framerate / frame cap (30, 60, 90, 120, unlimited).
- **Mod system** – add `.wad` / `.pk3` / `.iwad` / `.pwad` mods, reorder load priority, enable/disable mods, and bundle them for install.
- **Game data support** – bring your own `DOOM.WAD` / `DOOM2.WAD` / `FREEDOOM` IWAD.
- **One-click flow** – pick build, pick settings/mods, connect device, install.

## How it works

1. Connect your iPhone/iPad with a USB cable and trust the computer.
2. Open Doom iOS Installer.
3. Pick a Doom build/package to install (or point it at a local `.ipa`).
4. Choose FPS/settings and optional mods.
5. Click **Install to Device**.

The app downloads in parallel chunks, verifies the package, then hands off install to an available device installer backend.

## Device install backends

The installer auto-detects the best available backend on your Mac:

- `xcrun devicectl` (Xcode 15+, recommended)
- `ios-deploy` (if installed)
- `ideviceinstaller` / libimobiledevice (if installed)

If no backend is found, the app shows the exact missing tool and the command to install it.

## Build / run

Requires macOS 13+ and Swift 5.9+.

```bash
cd DoomIOSInstaller
swift run
```

To build a release binary:

```bash
swift build -c release
```

## Project layout

```
Sources/
  DoomIOSInstallerApp.swift   # App entry
  ContentView.swift           # Main UI
  Models.swift                # Build/settings/mod models
  DownloadManager.swift       # Parallel chunk downloader
  DeviceInstaller.swift       # USB device detection + install
  ModManager.swift            # Mod import / ordering
  InstallViewModel.swift      # App state + orchestration
Assets/
  hero.svg                    # UI hero art
  doom-mark.svg               # App mark/icon art
scripts/
  package_app.sh              # Build a .app bundle
```

## Notes / legal

- Doom is © id Software. This project does not distribute commercial game data.
- Use your own legally obtained IWADs (`DOOM.WAD`, `DOOM2.WAD`, etc.) or Freedoom.
- Installing apps on your own device may require Developer Mode / trusting the device depending on iOS version and install method.

## GitHub

This project is intended to be hosted as a normal GitHub repository. See `scripts/package_app.sh` for bundling.
