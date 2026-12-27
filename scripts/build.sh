#!/usr/bin/env bash
# Builds Silo Node.app into build/ or the --out folder, signed ad hoc with hardened runtime.
# Usage: scripts/build.sh [--dev] [--version X.Y.Z] [--build-number N] [--out FOLDER]
# Needs Xcode 16+ and Blood.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(sed -n 's/^    version: "\(.*\)"$/\1/p' package.blood)"
number=1
out=build
mode=()
while (($# > 0)); do
  case "$1" in
    --dev) mode=(--dev); shift ;;
    --version) version="${2:?--version needs a value}"; shift 2 ;;
    --build-number) number="${2:?--build-number needs a value}"; shift 2 ;;
    --out) out="${2:?--out needs a folder}"; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

app="$out/Silo Node.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
export MACOSX_DEPLOYMENT_TARGET=15.0
# The packages package.lock pins; nothing to do once they are cached.
blood pkg fetch >/dev/null
blood build silo_node.main ${mode[@]+"${mode[@]}"} -o "$app/Contents/MacOS/Silo Node"
xcrun actool Resources/Assets.xcassets --compile "$app/Contents/Resources" --platform macosx \
  --minimum-deployment-target 15.0 --app-icon AppIcon --output-partial-info-plist "$out/icon.plist" >/dev/null
cp Resources/Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Merge $out/icon.plist" "$app/Contents/Info.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $number" "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --sign - --options runtime "$app"
echo "Built: $app ($version, build $number)"
