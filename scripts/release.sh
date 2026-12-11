#!/usr/bin/env bash
# Builds, Developer ID signs, notarizes and staples Silo Node.app, packages it
# into a signed, notarized, and stapled DMG, and writes a SHA-256 checksum
# for macOS (Apple Silicon).
#
# Run on macOS with Xcode 16+, XcodeGen, and a Developer ID Application
# certificate in the active or --keychain keychain.
#
# Notarization uses either:
#   - App Store Connect API key environment variables:
#       APP_STORE_CONNECT_API_KEY_PATH
#       APP_STORE_CONNECT_API_KEY_KEY_ID
#       APP_STORE_CONNECT_API_KEY_ISSUER_ID
#   - or --keychain-profile <name> (stored with `xcrun notarytool store-credentials`).
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/release.sh --version X.Y.Z [options]

Options:
  --version VERSION          Release version (e.g. 0.1.0 or 0.1.0-rc.1)
  --build-number N           CFBundleVersion integer (default: 1)
  --out-dir DIR              Output directory for DMG and checksum (default: dist)
  --identity HASH_OR_NAME    Signing identity (default: Developer ID Application for --team-id)
  --team-id TEAM_ID          Apple Developer Team ID (default: $TEAM_ID or 298TA5KFL8)
  --keychain PATH            Keychain to pass to codesign and security
  --keychain-profile NAME    notarytool keychain profile (local alternative to ASC env vars)
  --skip-notarize            Sign and package DMG without submitting to Apple's notary service
  -h, --help                 Show this help
EOF
}

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
version=""
build_number="1"
out_dir="${repo_root}/dist"
identity="${DEVELOPER_ID_IDENTITY:-}"
team_id="${TEAM_ID:-298TA5KFL8}"
keychain="${SIGNING_KEYCHAIN:-}"
keychain_profile="${NOTARY_KEYCHAIN_PROFILE:-}"
skip_notarize=0

while (($# > 0)); do
  case "$1" in
    --version)
      version="${2:?--version needs a value}"
      shift 2
      ;;
    --build-number)
      build_number="${2:?--build-number needs a value}"
      shift 2
      ;;
    --out-dir)
      out_dir="${2:?--out-dir needs a value}"
      shift 2
      ;;
    --identity)
      identity="${2:?--identity needs a value}"
      shift 2
      ;;
    --team-id)
      team_id="${2:?--team-id needs a value}"
      shift 2
      ;;
    --keychain)
      keychain="${2:?--keychain needs a value}"
      shift 2
      ;;
    --keychain-profile)
      keychain_profile="${2:?--keychain-profile needs a value}"
      shift 2
      ;;
    --skip-notarize)
      skip_notarize=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "scripts/release.sh must run on macOS." >&2
  exit 1
fi

version="${version#v}"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?$ ]]; then
  echo "Invalid --version '${version}'; expected semantic version like 0.1.0 or 0.1.0-rc.1." >&2
  exit 1
fi
marketing_version="${version%%-*}"

if [[ ! "$build_number" =~ ^[1-9][0-9]*$ ]]; then
  echo "Invalid --build-number '${build_number}'; expected a positive integer." >&2
  exit 1
fi

if [[ ! "$team_id" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "Invalid Apple Team ID: ${team_id}" >&2
  exit 1
fi

notary_auth=()
if ((skip_notarize == 0)); then
  if [[ -n "$keychain_profile" ]]; then
    notary_auth=(--keychain-profile "$keychain_profile")
  else
    asc_key_path="${APP_STORE_CONNECT_API_KEY_PATH:-}"
    asc_key_id="${APP_STORE_CONNECT_API_KEY_KEY_ID:-}"
    asc_issuer_id="${APP_STORE_CONNECT_API_KEY_ISSUER_ID:-}"
    if [[ -z "$asc_key_path" || -z "$asc_key_id" || -z "$asc_issuer_id" ]]; then
      echo "Notarization requires APP_STORE_CONNECT_API_KEY_PATH, APP_STORE_CONNECT_API_KEY_KEY_ID, and APP_STORE_CONNECT_API_KEY_ISSUER_ID (or --keychain-profile)." >&2
      exit 1
    fi
    notary_auth=(--key "$asc_key_path" --key-id "$asc_key_id" --issuer "$asc_issuer_id")
  fi
fi

submit_notary() {
  local artifact="$1"
  local label="$2"
  local result_json="${tmp_dir}/notary-${label}-result.json"
  local notary_rc=0

  xcrun notarytool submit "$artifact" "${notary_auth[@]}" --wait --timeout 20m --output-format json > "$result_json" || notary_rc=$?

  local status=""
  local submission_id=""
  if [[ -s "$result_json" ]]; then
    status="$(python3 -c 'import json, sys
try:
    print(json.load(open(sys.argv[1])).get("status", ""))
except Exception:
    pass' "$result_json")"
    submission_id="$(python3 -c 'import json, sys
try:
    print(json.load(open(sys.argv[1])).get("id", ""))
except Exception:
    pass' "$result_json")"
  fi
  echo "Notarization submission (${label}) ${submission_id:-unknown}: ${status:-exit ${notary_rc}}"

  if ((notary_rc != 0)) || [[ "$status" != "Accepted" ]]; then
    if [[ -s "$result_json" ]]; then
      cat "$result_json" >&2
    fi
    if [[ -n "$submission_id" ]]; then
      xcrun notarytool log "$submission_id" "${notary_auth[@]}" >&2 || true
    fi
    echo "Notarization (${label}) failed (exit ${notary_rc}, status: ${status:-unknown})." >&2
    exit 1
  fi
}

if [[ -z "$identity" ]]; then
  find_args=(-v -p codesigning)
  if [[ -n "$keychain" ]]; then
    find_args+=("$keychain")
  fi
  identities="$(security find-identity "${find_args[@]}")"
  identity="$(printf '%s\n' "$identities" | awk -v team="(${team_id})" '/Developer ID Application:/ && index($0, team) { print $2; exit }')"
  if [[ -z "$identity" ]]; then
    echo "No valid Developer ID Application identity found for team ${team_id}." >&2
    exit 1
  fi
fi

mkdir -p "$out_dir"
out_dir="$(cd "$out_dir" && pwd)"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT

archive_path="${tmp_dir}/SiloNode.xcarchive"
derived_data="${tmp_dir}/DerivedData"

cd "$repo_root"
xcodegen generate --quiet

xcodebuild archive \
  -project SiloNode.xcodeproj \
  -scheme SiloNode \
  -configuration Release \
  -derivedDataPath "$derived_data" \
  -archivePath "$archive_path" \
  -destination 'generic/platform=macOS' \
  MARKETING_VERSION="$marketing_version" \
  CURRENT_PROJECT_VERSION="$build_number" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="-" \
  DEVELOPMENT_TEAM=""

app_src="${archive_path}/Products/Applications/Silo Node.app"
if [[ ! -d "$app_src" ]]; then
  echo "Archived app not found at ${app_src}." >&2
  exit 1
fi

stage_dir="${tmp_dir}/dmg-stage"
mkdir -p "$stage_dir"
app_path="${stage_dir}/Silo Node.app"
ditto "$app_src" "$app_path"

# Confirm arm64-only build and version metadata before signing.
arch_info="$(lipo -info "${app_path}/Contents/MacOS/Silo Node")"
if [[ "$arch_info" != *"Non-fat file:"*"is architecture: arm64" ]]; then
  echo "Expected thin arm64 binary, got: ${arch_info}" >&2
  exit 1
fi

actual_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${app_path}/Contents/Info.plist")"
actual_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "${app_path}/Contents/Info.plist")"
actual_minos="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "${app_path}/Contents/Info.plist")"
if [[ "$actual_version" != "$marketing_version" || "$actual_build" != "$build_number" ]]; then
  echo "Info.plist version mismatch: got ${actual_version} (${actual_build}), want ${marketing_version} (${build_number})." >&2
  exit 1
fi
if [[ "$actual_minos" != "15.0" ]]; then
  echo "Info.plist LSMinimumSystemVersion mismatch: got ${actual_minos}, want 15.0." >&2
  exit 1
fi

codesign_args=(
  --force
  --sign "$identity"
  --options runtime
  --timestamp
  --entitlements "${repo_root}/Sources/SiloNode/SiloNode.entitlements"
)
if [[ -n "$keychain" ]]; then
  codesign_args+=(--keychain "$keychain")
fi

codesign "${codesign_args[@]}" "$app_path"

app_requirement="anchor apple generic and identifier \"org.siloserver.node\" and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = \"${team_id}\""
codesign --verify --deep --strict --verbose=2 "$app_path"
codesign --verify --deep --strict -R="$app_requirement" "$app_path"

details="$(codesign -dvvv "$app_path" 2>&1)"
if ! grep -Eq 'flags=0x[0-9a-fA-F]+\(.*runtime.*\)' <<< "$details"; then
  echo "Signed app does not have hardened runtime enabled." >&2
  exit 1
fi
if ! grep -Eq '^Timestamp=' <<< "$details"; then
  echo "Signed app does not carry a secure timestamp." >&2
  exit 1
fi

if ((skip_notarize == 0)); then
  app_zip="${tmp_dir}/Silo-Node-app.zip"
  ditto -c -k --keepParent "$app_path" "$app_zip"
  submit_notary "$app_zip" "app"
  rm -f "$app_zip"
  xcrun stapler staple "$app_path"
  xcrun stapler validate "$app_path"
  spctl --assess -vv --type execute "$app_path"
fi

ln -s /Applications "${stage_dir}/Applications"

dmg_name="Silo-Node-${version}-arm64.dmg"
dmg_path="${out_dir}/${dmg_name}"
rm -f "$dmg_path" "${dmg_path}.sha256"

hdiutil create \
  -volname "Silo Node" \
  -srcfolder "$stage_dir" \
  -ov \
  -format UDZO \
  "$dmg_path"

dmg_sign_args=(
  --force
  --sign "$identity"
  --timestamp
)
if [[ -n "$keychain" ]]; then
  dmg_sign_args+=(--keychain "$keychain")
fi
codesign "${dmg_sign_args[@]}" "$dmg_path"
codesign --verify --verbose=2 "$dmg_path"

if ((skip_notarize == 0)); then
  submit_notary "$dmg_path" "dmg"
  xcrun stapler staple "$dmg_path"
  xcrun stapler validate "$dmg_path"
  spctl --assess -vv --type open --context context:primary-signature "$dmg_path"
fi

(
  cd "$out_dir"
  shasum -a 256 "$dmg_name" > "${dmg_name}.sha256"
  shasum -a 256 -c "${dmg_name}.sha256"
)

echo "Packaged: ${dmg_path}"
