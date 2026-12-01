#!/bin/sh
# Crea ClaudePace.app
set -e
cd "$(dirname "$0")"
swift build -c release
app=ClaudePace.app/Contents
mkdir -p "$app/MacOS"
cp "$(swift build -c release --show-bin-path)/TokenWidget" "$app/MacOS/ClaudePace"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>ClaudePace</string>
  <key>CFBundleIdentifier</key><string>local.claudepace</string>
  <key>CFBundleName</key><string>ClaudePace</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - ClaudePace.app
echo "Pronto: ClaudePace.app"
