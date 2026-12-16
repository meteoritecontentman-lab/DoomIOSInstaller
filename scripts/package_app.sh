#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
NAME="DoomIOSInstaller"
BUILD_DIR="$ROOT/.build/release"
APP_DIR="$ROOT/$NAME.app"

echo "==> Building release binary"
swift build -c release

echo "==> Packaging $NAME.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>DoomIOSInstaller</string>
  <key>CFBundleDisplayName</key><string>Doom iOS Installer</string>
  <key>CFBundleIdentifier</key><string>local.doomiosinstaller.app</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>DoomIOSInstaller</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

cp "$BUILD_DIR/$NAME" "$APP_DIR/Contents/MacOS/$NAME"
chmod +x "$APP_DIR/Contents/MacOS/$NAME"

echo "==> Built $APP_DIR"
echo "Run: open '$APP_DIR'"
