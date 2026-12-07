#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TickBar"
APP_BUNDLE="${ROOT_DIR}/dist/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"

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

echo "Building ${APP_NAME} (release)..."
swift build -c release "${SWIFT_FLAGS[@]}"

BIN_PATH="$(swift build -c release "${SWIFT_FLAGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Ad-hoc sign locally so macOS runs the bundle cleanly
codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true

echo "Built app bundle: ${APP_BUNDLE}"
echo "Launch with: open \"${APP_BUNDLE}\""
