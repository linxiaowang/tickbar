#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TickBar"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"

UNIVERSAL=false
PACKAGE=false
VERSION="${VERSION:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --universal)
            UNIVERSAL=true
            shift
            ;;
        --package)
            PACKAGE=true
            shift
            ;;
        --version)
            VERSION="${2:-}"
            shift 2
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

cd "${ROOT_DIR}"

SWIFT_FLAGS=()
if [[ -n "${TICKBAR_SPM_CACHE_ROOT:-}" ]]; then
    export CLANG_MODULE_CACHE_PATH="${TICKBAR_SPM_CACHE_ROOT}/clang"
    SWIFT_FLAGS+=(
        --disable-sandbox
        --cache-path "${TICKBAR_SPM_CACHE_ROOT}/cache"
        --config-path "${TICKBAR_SPM_CACHE_ROOT}/config"
        --security-path "${TICKBAR_SPM_CACHE_ROOT}/security"
    )
fi

ARCH_FLAGS=()
if [[ "${UNIVERSAL}" == "true" ]]; then
    ARCH_FLAGS+=(--arch arm64 --arch x86_64)
    echo "Building ${APP_NAME} (release, universal arm64 + x86_64)..."
else
    echo "Building ${APP_NAME} (release)..."
fi

swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"}

BIN_PATH="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${SWIFT_FLAGS[@]+"${SWIFT_FLAGS[@]}"} --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Update bundle version if explicitly provided (e.g. from Git tag v0.1.0 -> 0.1.0)
CLEAN_VERSION="${VERSION#v}"
if [[ -n "${CLEAN_VERSION}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${CLEAN_VERSION}" "${CONTENTS_DIR}/Info.plist"
fi

# Ad-hoc sign so macOS executes the bundle cleanly
codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true

echo "Built app bundle: ${APP_BUNDLE}"

if [[ "${PACKAGE}" == "true" ]]; then
    TAG_SUFFIX=""
    if [[ -n "${VERSION}" ]]; then
        TAG_SUFFIX="-${VERSION}"
    fi
    ARCH_SUFFIX="macOS"
    if [[ "${UNIVERSAL}" == "true" ]]; then
        ARCH_SUFFIX="macOS-universal"
    fi

    ZIP_PATH="${DIST_DIR}/${APP_NAME}${TAG_SUFFIX}-${ARCH_SUFFIX}.zip"
    DMG_PATH="${DIST_DIR}/${APP_NAME}${TAG_SUFFIX}-${ARCH_SUFFIX}.dmg"
    DMG_STAGING="${DIST_DIR}/dmg-staging"

    rm -f "${ZIP_PATH}" "${DMG_PATH}"
    rm -rf "${DMG_STAGING}"

    # Package .zip preserving macOS app bundle metadata
    ditto -c -k --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"
    echo "Created zip: ${ZIP_PATH}"

    # Package drag-to-Applications .dmg
    mkdir -p "${DMG_STAGING}"
    cp -R "${APP_BUNDLE}" "${DMG_STAGING}/"
    ln -s /Applications "${DMG_STAGING}/Applications"
    hdiutil create \
        -volname "${APP_NAME}" \
        -srcfolder "${DMG_STAGING}" \
        -ov \
        -format UDZO \
        "${DMG_PATH}" >/dev/null
    rm -rf "${DMG_STAGING}"
    echo "Created dmg: ${DMG_PATH}"

    # Generate SHA-256 checksums
    (
        cd "${DIST_DIR}"
        shasum -a 256 "$(basename "${DMG_PATH}")" "$(basename "${ZIP_PATH}")" > SHA256SUMS.txt
    )
    echo "Created checksums: ${DIST_DIR}/SHA256SUMS.txt"
else
    echo "Launch with: open \"${APP_BUNDLE}\""
fi
