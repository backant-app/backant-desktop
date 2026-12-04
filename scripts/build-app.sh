#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Backant"
BUNDLE_ID="app.backant.desktop"
VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
if [ -z "$VERSION" ]; then
  echo "✖ VERSION file is empty or missing at $ROOT_DIR/VERSION"
  exit 1
fi
BUILD_NUMBER="$(echo "$VERSION" | awk -F. '{ printf "%d", ($1 * 10000) + ($2 * 100) + $3 }')"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"

echo "🔨 Building ${APP_NAME} (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/BackantMenuBar"
if [ ! -f "$BIN_PATH" ]; then
  echo "✖ Compiled binary not found at $BIN_PATH"
  exit 1
fi

echo "📦 Packaging ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APP_BUNDLE/Contents/Frameworks"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}" 2>/dev/null || true

SPARKLE_FW="$ROOT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
if [ -d "$SPARKLE_FW" ]; then
  ditto "$SPARKLE_FW" "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
fi

# Bundle official HIG-scaled Backant ant icons for Menu Bar + Dock + UI
cp "$ROOT_DIR/Resources/backant-menubar-ant.png" "$APP_BUNDLE/Contents/Resources/backant-menubar-ant.png"
cp "$ROOT_DIR/Resources/backant-dock-icon-1024.png" "$APP_BUNDLE/Contents/Resources/backant-dock-icon-1024.png"
cp "$ROOT_DIR/Resources/backant-app-icon-1024.png" "$APP_BUNDLE/Contents/Resources/backant-app-icon-1024.png"

BRAND_PNG="$ROOT_DIR/Resources/backant-dock-icon-1024.png"
if [ -f "$BRAND_PNG" ] && command -v sips >/dev/null && command -v iconutil >/dev/null; then
  ICONSET_DIR="$ROOT_DIR/.build/AppIcon.iconset"
  rm -rf "$ICONSET_DIR"
  mkdir -p "$ICONSET_DIR"
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$BRAND_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null 2>&1 || true
    sz2=$((sz * 2))
    sips -z "$sz2" "$sz2" "$BRAND_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null 2>&1 || true
  done
  iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" >/dev/null 2>&1 || true
  rm -rf "$ICONSET_DIR"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>SUFeedURL</key>
  <string>https://github.com/backant-app/backant-desktop/releases/latest/download/appcast.xml</string>
  <key>SUPublicEDKey</key>
  <string>atWq5gTYuJp3a6jad7halE7SpQAF4jCwtT/lisF8jbk=</string>
  <key>SUEnableAutomaticChecks</key>
  <true/>
</dict>
</plist>
EOF

if [ -d "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework" ]; then
  codesign --force --deep --sign - "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework" >/dev/null 2>&1 || true
fi
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
echo "✔ Built: $APP_BUNDLE"

if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "$APP_BUNDLE" "/Applications/${APP_NAME}.app"
  echo "✔ Installed to /Applications/${APP_NAME}.app"
fi
