#!/bin/sh
# Crea Vaikian.app
set -e
cd "$(dirname "$0")"
swift build -c release --arch arm64 --arch x86_64
app=Vaikian.app/Contents
mkdir -p "$app/MacOS"
cp "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/TokenWidget" "$app/MacOS/Vaikian"
mkdir -p "$app/Resources/lang" && cp assets/AppIcon.icns assets/logo.svg "$app/Resources/" && cp lang/*.json "$app/Resources/lang/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Vaikian</string>
  <key>CFBundleIdentifier</key><string>local.vaikian</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleName</key><string>Vaikian</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2.0</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>it</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Vaikian.app
echo "Pronto: Vaikian.app"
