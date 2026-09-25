#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/module-cache dist/ClashMenuMonitorCommunity.app/Contents/MacOS dist/ClashMenuMonitorCommunity.app/Contents/Resources
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="${1:-$(uname -m)}"
case "$ARCH" in
  arm64|x86_64) ARCHITECTURES=("$ARCH") ;;
  universal) ARCHITECTURES=(arm64 x86_64) ;;
  *) echo 'Usage: bash build.sh [arm64|x86_64|universal]'; exit 1 ;;
esac
xcrun swift -module-cache-path "$PWD/build/module-cache" Scripts/make-icon.swift "$PWD/build/AppIcon.iconset"
/usr/bin/iconutil -c icns build/AppIcon.iconset -o dist/ClashMenuMonitorCommunity.app/Contents/Resources/AppIcon.icns
for TARGET_ARCH in "${ARCHITECTURES[@]}"; do
xcrun swiftc -swift-version 5 -O -sdk "$SDK_PATH" -target "$TARGET_ARCH-apple-macosx13.0" \
  -module-cache-path "$PWD/build/module-cache" -framework AppKit \
  Sources/Configuration.swift Sources/Core.swift Sources/Control.swift Sources/Candidates.swift Sources/ProbeDownload.swift Sources/Monitor.swift Sources/StatusContentView.swift Sources/Preferences.swift Sources/App.swift Sources/main.swift \
  -o "build/ClashMenuMonitor-$TARGET_ARCH"
done
if [ "$ARCH" = universal ]; then
  xcrun lipo -create build/ClashMenuMonitor-arm64 build/ClashMenuMonitor-x86_64 -output dist/ClashMenuMonitorCommunity.app/Contents/MacOS/ClashMenuMonitor
else
  cp "build/ClashMenuMonitor-$ARCH" dist/ClashMenuMonitorCommunity.app/Contents/MacOS/ClashMenuMonitor
fi
cp Resources/Info.plist dist/ClashMenuMonitorCommunity.app/Contents/Info.plist
chmod +x dist/ClashMenuMonitorCommunity.app/Contents/MacOS/ClashMenuMonitor
/usr/bin/plutil -lint dist/ClashMenuMonitorCommunity.app/Contents/Info.plist
/usr/bin/codesign --force --sign - --identifier local.ClashMenuMonitor.Community dist/ClashMenuMonitorCommunity.app
/usr/bin/codesign --verify --strict dist/ClashMenuMonitorCommunity.app
printf 'Built: %s/dist/ClashMenuMonitorCommunity.app (%s)\n' "$PWD" "$ARCH"
