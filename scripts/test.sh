#!/usr/bin/env bash
# Runs the unit tests. Needs Xcode 16+ and XcodeGen.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
xcodebuild -project SiloNode.xcodeproj -scheme SiloNode -derivedDataPath build -destination 'platform=macOS' test
