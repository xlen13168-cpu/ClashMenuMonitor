#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/module-cache
xcrun swiftc -swift-version 5 -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
  -module-cache-path "$PWD/build/module-cache" Sources/Configuration.swift Sources/Core.swift Sources/Control.swift Sources/Candidates.swift Sources/ProbeDownload.swift Sources/Monitor.swift Tests/main.swift -o build/ClashMenuMonitorTests
build/ClashMenuMonitorTests
