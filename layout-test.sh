#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/module-cache
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/build/module-cache" -framework AppKit \
  Sources/Configuration.swift Sources/Core.swift Sources/StatusContentView.swift Tests/status-layout.swift -o build/ClashMenuMonitorLayoutPreview
build/ClashMenuMonitorLayoutPreview
