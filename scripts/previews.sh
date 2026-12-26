#!/usr/bin/env bash
# Draws every state of the panel, the setup window and the menu bar item to PNG files.
# Usage: scripts/previews.sh FOLDER   Run scripts/build.sh first: the images come from that app.
set -euo pipefail
out="${1:?usage: scripts/previews.sh FOLDER}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
cd "$(dirname "$0")/.."
# In a copy of the app, so the program finds the app's icon and menu bar mark.
app="build/Previews.app"
rm -rf "$app"
cp -R "build/Silo Node.app" "$app"
blood build silo_node.previews.main --dev -o "$app/Contents/MacOS/Silo Node"
codesign --force --sign - "$app"
"$app/Contents/MacOS/Silo Node" "$out"
