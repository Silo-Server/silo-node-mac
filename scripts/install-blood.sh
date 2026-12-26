#!/usr/bin/env bash
# Installs the Blood release this repository pins, checked by SHA-256, for CI and signed builds.
# Usage: scripts/install-blood.sh [FOLDER]   In GitHub Actions it also adds Blood to PATH.
set -euo pipefail
version=0.0.24
sha256=092cfc0b1a1b47b59e237d0ccf419a0c39ccc57e2f88b348fea947490574fac7

pinned="$(sed -n 's/^    toolchain: "\(.*\)"$/\1/p' "$(dirname "$0")/../package.blood")"
if [[ "$pinned" != "$version" ]]; then
  echo "package.blood pins Blood ${pinned}, but this script installs ${version}." >&2
  exit 1
fi

dest="${1:-${RUNNER_TEMP:?name a folder}/blood}"
mkdir -p "$dest"
archive="$(mktemp -d)/blood.tar.gz"
curl -fsSL --retry 3 -o "$archive" \
  "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-macos-arm64.tar.gz"
echo "$sha256  $archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$dest"
"$dest/blood" --version
if [[ -n "${GITHUB_PATH:-}" ]]; then echo "$dest" >> "$GITHUB_PATH"; fi
