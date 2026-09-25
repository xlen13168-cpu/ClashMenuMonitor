#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/module-cache
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/build/module-cache" \
  Sources/Configuration.swift Sources/Core.swift Sources/Control.swift Sources/Candidates.swift Sources/ProbeDownload.swift \
  Tests/SocketSwitch.swift -o build/SocketSwitchTest
python3 Tests/socket_integration.py
