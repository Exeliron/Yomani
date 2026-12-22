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

echo "→ Compiling Yomani.app (Release)..."
xcodebuild \
  -project Yomani.xcodeproj \
  -scheme Yomani \
  -configuration Release \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

APP_SRC="build/Build/Products/Release/Yomani.app"
APP_DEST="/Applications/Yomani.app"

echo "→ Signing Yomani.app (ad-hoc)..."
if [ -d "$APP_SRC/Contents/Frameworks" ]; then
  find "$APP_SRC/Contents/Frameworks" -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) -exec codesign --force --sign - {} \;
fi
codesign --force --sign - "$APP_SRC"

echo "→ Installing to $APP_DEST..."
osascript -e 'tell application "Yomani" to quit' 2>/dev/null || true
sleep 0.5
rm -rf "$APP_DEST"
ditto "$APP_SRC" "$APP_DEST"
xattr -dr com.apple.quarantine "$APP_DEST" 2>/dev/null || true

echo "✓ Installed! Launching /Applications/Yomani.app..."
open "$APP_DEST"
