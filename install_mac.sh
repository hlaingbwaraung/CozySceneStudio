#!/usr/bin/env bash
set -euo pipefail

# CozyScene Studio — One-Step macOS Installer
# Compiles the native SwiftUI app, generates AppIcon.icns, packages the .app bundle,
# installs into /Applications, and launches it.

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: This installer must be run on macOS (detected: $(uname -s))."
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

if ! command -v swift >/dev/null 2>&1; then
  echo "Xcode Command Line Tools are required to compile CozyScene Studio."
  echo "Launching Apple's installer — re-run ./install_mac.sh once installation finishes."
  xcode-select --install || true
  exit 1
fi

APP_NAME="CozySceneStudio"
DISPLAY_NAME="CozyScene Studio"
BUNDLE_ID="com.cozyscenestudio.app"
BUILD_DIR=".build/release"
APP_BUNDLE="${APP_NAME}.app"
INSTALL_DEST="/Applications/${DISPLAY_NAME}.app"

echo "1/4 Compiling ${DISPLAY_NAME} (release)..."
swift build -c release

echo "2/4 Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BUILD_DIR}/${APP_NAME}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Copy default scene image, pixel-exact item masks & SwiftPM resource bundles
cp "Sources/CozySceneCore/Resources/Cozy_Rainy_Night_Study_Room.png" "${APP_BUNDLE}/Contents/Resources/"
if [ -d "Sources/CozySceneCore/Resources/Masks" ]; then
  cp -R "Sources/CozySceneCore/Resources/Masks" "${APP_BUNDLE}/Contents/Resources/"
fi
for bundle in "${BUILD_DIR}"/*.bundle; do
  if [ -d "${bundle}" ]; then
    cp -R "${bundle}" "${APP_BUNDLE}/Contents/Resources/"
  fi
done

# Generate native macOS .icns icon from Assets/AppIcon.png if available
ICON_PLIST_ENTRY=""
if [ -f "Assets/AppIcon.png" ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  echo "    Generating macOS AppIcon.icns..."
  ICON_TMP="$(mktemp -d)"
  ICONSET_DIR="${ICON_TMP}/AppIcon.iconset"
  mkdir -p "${ICONSET_DIR}"
  for sz in 16 32 128 256 512; do
    sips -z "${sz}" "${sz}" "Assets/AppIcon.png" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "${sz2}" "${sz2}" "Assets/AppIcon.png" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "${ICONSET_DIR}" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
  rm -rf "${ICON_TMP}"
  ICON_PLIST_ENTRY="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
fi

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.3.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
${ICON_PLIST_ENTRY}
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

# Ad-hoc sign so macOS Gatekeeper allows local launch cleanly
if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true
fi

if [[ "${SKIP_INSTALL:-0}" == "1" ]]; then
  echo "Built ${APP_BUNDLE} (SKIP_INSTALL=1)"
  exit 0
fi

echo "3/4 Installing to ${INSTALL_DEST}..."
# Quit any currently running older instance so macOS launches the newly installed version
osascript -e "tell application \"${DISPLAY_NAME}\" to quit" >/dev/null 2>&1 || true
pkill -x "${APP_NAME}" >/dev/null 2>&1 || true
sleep 0.6

LEGACY_DEST="/Applications/${APP_NAME}.app"
if [ -w "/Applications" ]; then
  rm -rf "${INSTALL_DEST}" "${LEGACY_DEST}"
  cp -R "${APP_BUNDLE}" "${INSTALL_DEST}"
  xattr -cr "${INSTALL_DEST}" >/dev/null 2>&1 || true
else
  sudo rm -rf "${INSTALL_DEST}" "${LEGACY_DEST}"
  sudo cp -R "${APP_BUNDLE}" "${INSTALL_DEST}"
  sudo xattr -cr "${INSTALL_DEST}" >/dev/null 2>&1 || true
fi

echo "4/4 Launching ${DISPLAY_NAME} v1.3.0..."
open -n "${INSTALL_DEST}"
echo "Installed successfully at: ${INSTALL_DEST}"
