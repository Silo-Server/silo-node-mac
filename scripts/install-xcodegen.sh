#!/usr/bin/env bash
# Install the same XcodeGen release for CI tests and signed builds.
set -euo pipefail

version=2.49.1
sha256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
dist="$(mktemp -d "$RUNNER_TEMP/xcodegen.XXXXXXXX")"
cd "$dist"

curl -fsSL --retry 3 -o xcodegen.zip \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
echo "$sha256  xcodegen.zip" | shasum -a 256 -c -
# Keep SettingPresets alongside the executable in the release layout.
unzip -q xcodegen.zip
test -x xcodegen/bin/xcodegen
echo "$dist/xcodegen/bin" >> "$GITHUB_PATH"
