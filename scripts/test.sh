#!/usr/bin/env bash
# Checks the source and runs the tests. Needs Xcode 16+ and Blood.
set -euo pipefail
cd "$(dirname "$0")/.."
# The packages package.lock pins; nothing to do once they are cached.
blood pkg fetch >/dev/null
blood check src
blood test src
