#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo "→ Updating Yomani repository..."
git pull --ff-only origin main || true

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "→ Installing XcodeGen via Homebrew..."
  brew install xcodegen
fi

echo "→ Generating Yomani.xcodeproj..."
xcodegen generate

APP_BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP_VERSION="1.0.${APP_BUILD}"
echo "→ Compiling Yomani.app v${APP_VERSION} (build ${APP_BUILD}, Release)..."
xcodebuild \
  -project Yomani.xcodeproj \
  -scheme Yomani \
  -configuration Release \
  -derivedDataPath build \
  MARKETING_VERSION="$APP_VERSION" \
  CURRENT_PROJECT_VERSION="$APP_BUILD" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

APP_SRC="build/Build/Products/Release/Yomani.app"
APP_DEST="/Applications/Yomani.app"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APP_SRC/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APP_BUILD" "$APP_SRC/Contents/Info.plist"

SIGN_IDENTITY="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "Yomani Local"; then
  SIGN_IDENTITY="Yomani Local"
elif FIRST_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')" && [ -n "$FIRST_ID" ]; then
  SIGN_IDENTITY="$FIRST_ID"
fi

echo "→ Signing Yomani.app (identity: ${SIGN_IDENTITY})..."
if [ -d "$APP_SRC/Contents/Frameworks" ]; then
  find "$APP_SRC/Contents/Frameworks" -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) -exec codesign --force --sign "$SIGN_IDENTITY" {} \;
fi
codesign --force --sign "$SIGN_IDENTITY" --entitlements Resources/Yomani.entitlements "$APP_SRC"

echo "→ Installing to $APP_DEST..."
osascript -e 'tell application "Yomani" to quit' 2>/dev/null || true
sleep 0.5
rm -rf "$APP_DEST"
ditto "$APP_SRC" "$APP_DEST"
xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true

echo "✓ Installed! Launching /Applications/Yomani.app..."
open "$APP_DEST"
