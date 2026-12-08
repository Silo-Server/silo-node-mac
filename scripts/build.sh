#!/usr/bin/env bash
# Generates the Xcode project and builds Silo Node (ad hoc signed).
# Usage: scripts/build.sh [Debug|Release]   Needs Xcode 16+ and XcodeGen.
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-Debug}"
xcodegen generate --quiet
xcodebuild -project SiloNode.xcodeproj -scheme SiloNode -configuration "$configuration" \
    -derivedDataPath build -destination 'platform=macOS' build
echo "Built: build/Build/Products/$configuration/Silo Node.app"
