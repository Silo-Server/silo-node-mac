#!/usr/bin/env bash
# Checks the source and runs the tests. Needs Xcode 16+ and Blood.
set -euo pipefail
cd "$(dirname "$0")/.."
blood check src
blood test src
