#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="OmniBar"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "Building ${APP_NAME} (release, arm64)..."
swift build -c release --arch arm64

BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: Binary not found at $BIN_PATH" >&2
    exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

cat <<'PLIST' > "${CONTENTS_DIR}/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>OmniBar</string>
    <key>CFBundleIdentifier</key>
    <string>com.lellansin.OmniBar</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>OmniBar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>OmniBar uses Automation to run workflow plugins that interact with other applications.</string>
    <key>NSUserActivityTypes</key>
    <array>
        <string>NSUserActivityTypeBrowsingWeb</string>
    </array>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>CFBundleURLName</key>
            <string>Web site URL</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>http</string>
                <string>https</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

LOCAL_SIGNING_ENV="${HOME}/.config/omnibar/signing.env"
if [[ -z "${SIGN_IDENTITY:-}" && -f "$LOCAL_SIGNING_ENV" ]]; then
    # shellcheck disable=SC1090
    source "$LOCAL_SIGNING_ENV"
fi

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
CODESIGN_ARGS=(--force --deep --sign "$SIGN_IDENTITY")

if [[ -n "${SIGN_KEYCHAIN:-}" ]]; then
    if [[ -n "${SIGN_KEYCHAIN_PASSWORD:-}" ]]; then
        security unlock-keychain -p "$SIGN_KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN"
    fi
    CODESIGN_ARGS+=(--keychain "$SIGN_KEYCHAIN")
fi

echo "Signing ${APP_BUNDLE} with identity: ${SIGN_IDENTITY}..."
codesign "${CODESIGN_ARGS[@]}" "$APP_BUNDLE"

echo "Verifying..."
file "${MACOS_DIR}/${APP_NAME}"
otool -l "${MACOS_DIR}/${APP_NAME}" | grep -A3 LC_BUILD_VERSION
codesign -vvv --deep --strict "$APP_BUNDLE"
codesign -d -r - "$APP_BUNDLE" 2>&1 || true
echo "Done: ${APP_BUNDLE}"
