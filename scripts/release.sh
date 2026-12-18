#!/usr/bin/env bash
set -euo pipefail

# LumiCleaner Release Build, Developer ID Signing, Apple Notarization & DMG Packaging Script
#
# Required environment variables for signed & notarized release:
#   DEVELOPER_ID_APP="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="lumicleaner-notary"   # created via: xcrun notarytool store-credentials
# Optional:
#   DEVELOPMENT_TEAM="YOURTEAMID"
#   VERSION="0.1.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
BUILD_DIR="${ROOT_DIR}/build/ReleaseArchive"
VERSION="${VERSION:-0.1.0}"
APP_NAME="LumiCleaner"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"

echo "==> 1. Running full LumiCore unit test suite..."
swift test --package-path "${ROOT_DIR}/Packages/LumiCore"

echo "==> 2. Building Release universal binary (${APP_NAME}.app + ${APP_NAME}Helper)..."
rm -rf "${BUILD_DIR}" "${DIST_DIR}"
mkdir -p "${DIST_DIR}"

XCODE_ARGS=(
  -project "${ROOT_DIR}/LumiCleaner.xcodeproj"
  -scheme "${APP_NAME}"
  -configuration Release
  -derivedDataPath "${BUILD_DIR}"
)

if [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
  XCODE_ARGS+=(DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM}")
fi
if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
  XCODE_ARGS+=(CODE_SIGN_IDENTITY="${DEVELOPER_ID_APP}" CODE_SIGN_STYLE=Manual)
fi

xcodebuild "${XCODE_ARGS[@]}" build

APP_PATH="${BUILD_DIR}/Build/Products/Release/${APP_NAME}.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "ERROR: Built app not found at ${APP_PATH}" >&2
  exit 1
fi

if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
  echo "==> 3. Signing embedded Helper and App with Developer ID (Hardened Runtime)..."
  codesign --force --options runtime --timestamp \
    --sign "${DEVELOPER_ID_APP}" \
    "${APP_PATH}/Contents/MacOS/LumiCleanerHelper"

  codesign --force --deep --options runtime --timestamp \
    --sign "${DEVELOPER_ID_APP}" \
    "${APP_PATH}"

  codesign --verify --deep --strict --verbose=2 "${APP_PATH}"
fi

echo "==> 4. Creating distributable DMG..."
STAGING_DIR="${BUILD_DIR}/dmg-staging"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_PATH}" "${STAGING_DIR}/"
ln -s /Applications "${STAGING_DIR}/Applications"

DMG_PATH="${DIST_DIR}/${DMG_NAME}"
hdiutil create -volname "${APP_NAME}" \
  -srcfolder "${STAGING_DIR}" \
  -ov -format UDZO \
  "${DMG_PATH}"

if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
  codesign --force --timestamp --sign "${DEVELOPER_ID_APP}" "${DMG_PATH}"
fi

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "==> 5. Submitting DMG for Apple Notarization..."
  xcrun notarytool submit "${DMG_PATH}" \
    --keychain-profile "${NOTARY_PROFILE}" \
    --wait

  echo "==> 6. Stapling notarization ticket..."
  xcrun stapler staple "${DMG_PATH}"
  xcrun stapler validate "${DMG_PATH}"
  spctl --assess --type open --context context:primary-signature --verbose "${DMG_PATH}" || true
else
  echo "==> Skipping notarization (set NOTARY_PROFILE to enable Apple Notarization)."
fi

echo "==> Done! Artifact ready at: ${DMG_PATH}"
