#!/bin/sh
# Crea Vaikiak.app
set -e
cd "$(dirname "$0")"
swift build -c release
app=Vaikiak.app/Contents
mkdir -p "$app/MacOS"
cp "$(swift build -c release --show-bin-path)/TokenWidget" "$app/MacOS/Vaikiak"
mkdir -p "$app/Resources/lang" && cp assets/AppIcon.icns "$app/Resources/" && cp lang/*.json "$app/Resources/lang/"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>Vaikiak</string>
  <key>CFBundleIdentifier</key><string>local.vaikiak</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleName</key><string>Vaikiak</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Vaikiak.app
echo "Pronto: Vaikiak.app"
