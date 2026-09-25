#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/module-cache
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/build/module-cache" -framework AppKit \
  Sources/Configuration.swift Sources/Core.swift Sources/Control.swift Sources/Candidates.swift Sources/ProbeDownload.swift \
  Sources/Preferences.swift Tests/SettingsUITests.swift -o build/PreferencesTests
build/PreferencesTests
