#!/bin/bash
# Builds NetCheck and assembles build/NetCheck.app.
#
#   scripts/build-app.sh               build for this Mac
#   scripts/build-app.sh --universal   build for both Apple silicon and Intel
#   scripts/build-app.sh --install     also copy the app to /Applications
#   scripts/build-app.sh --zip         also write build/NetCheck-<version>.zip
#
# Options can be combined.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="NetCheck"
APP_DIR="build/${APP_NAME}.app"

INSTALL=false
ZIP=false
BUILD_FLAGS=(-c release)
for option in "$@"; do
    case "${option}" in
        --universal) BUILD_FLAGS+=(--arch arm64 --arch x86_64) ;;
        --install) INSTALL=true ;;
        --zip) ZIP=true ;;
        *)
            echo "Unknown option: ${option}" >&2
            exit 2
            ;;
    esac
done

swift build "${BUILD_FLAGS[@]}"
BIN_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"

mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp -f "${BIN_DIR}/${APP_NAME}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
cp -f AppBundle/Info.plist "${APP_DIR}/Contents/Info.plist"
cp -f AppBundle/AppIcon.icns "${APP_DIR}/Contents/Resources/AppIcon.icns"
for localization in AppBundle/*.lproj; do
    cp -Rf "${localization}" "${APP_DIR}/Contents/Resources/"
done

# SwiftPM can stamp the binary with the deployment target as its SDK version.
# macOS reads that stamp to decide which look and layout rules an app gets, so a
# wrong one makes the app render with the macOS 13 design on newer systems.
# Stamp the SDK that was really used.
MIN_OS="$(plutil -extract LSMinimumSystemVersion raw AppBundle/Info.plist)"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
EXECUTABLE="${APP_DIR}/Contents/MacOS/${APP_NAME}"
vtool -set-build-version macos "${MIN_OS}" "${SDK_VERSION}" -replace \
    -output "${EXECUTABLE}" "${EXECUTABLE}"

# Ad-hoc signature: enough to run locally, post notifications and register as a login item.
codesign --force --sign - "${APP_DIR}"

echo "Built ${APP_DIR}"

if [[ "${ZIP}" == true ]]; then
    VERSION="$(plutil -extract CFBundleShortVersionString raw AppBundle/Info.plist)"
    ARCHIVE="build/${APP_NAME}-${VERSION}.zip"
    ditto -c -k --sequesterRsrc --keepParent "${APP_DIR}" "${ARCHIVE}"
    echo "Packaged ${ARCHIVE}"
fi

if [[ "${INSTALL}" == true ]]; then
    ditto "${APP_DIR}" "/Applications/${APP_NAME}.app"
    echo "Installed /Applications/${APP_NAME}.app"
fi
