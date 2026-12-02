#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Backant"
VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
if [ -z "$VERSION" ]; then
  echo "✖ VERSION file is empty or missing at $ROOT_DIR/VERSION"
  exit 1
fi
ARCH="$(uname -m)"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
DMG_PATH="$ROOT_DIR/dist/${DMG_NAME}"
STAGING_DIR="$ROOT_DIR/.build/dmg-staging"

# 1. Build fresh .app bundle
"$ROOT_DIR/scripts/build-app.sh"

if [ ! -d "$APP_BUNDLE" ]; then
  echo "✖ App bundle not found at $APP_BUNDLE"
  exit 1
fi

# 2. Prepare clean DMG staging folder (Backant.app + Applications symlink)
echo "💿 Packaging ${DMG_NAME}..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

# 3. Create compressed read-only DMG
hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

rm -rf "$STAGING_DIR"

# 4. Generate SHA-256 checksum
shasum -a 256 "$DMG_PATH" > "${DMG_PATH}.sha256"

echo "✔ Built DMG: $DMG_PATH"
cat "${DMG_PATH}.sha256"
