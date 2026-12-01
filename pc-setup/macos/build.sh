#!/bin/sh
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
APP_NAME="Очистка ТВ"
DIST="$ROOT/dist"
BUILD="$ROOT/build"
APP="$DIST/$APP_NAME.app"
BIN_NAME="cleaner-tv"

mkdir -p "$BUILD" "$DIST"

echo "==> Сборка universal binary (arm64 + amd64)"
CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags "-s -w" -o "$BUILD/${BIN_NAME}-arm64" .
CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -trimpath -ldflags "-s -w" -o "$BUILD/${BIN_NAME}-amd64" .
lipo -create "$BUILD/${BIN_NAME}-arm64" "$BUILD/${BIN_NAME}-amd64" -output "$BUILD/${BIN_NAME}-universal"

echo "==> Формирование $APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/${BIN_NAME}-universal" "$APP/Contents/MacOS/$BIN_NAME"
chmod +x "$APP/Contents/MacOS/$BIN_NAME"
cp "$ROOT/macos/Info.plist" "$APP/Contents/Info.plist"

echo "==> Иконка AppIcon.icns"
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
SRC_ICON="$ROOT/macos/AppIcon.png"
sips -z 16 16 "$SRC_ICON" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$SRC_ICON" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$SRC_ICON" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$SRC_ICON" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$SRC_ICON" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$SRC_ICON" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$SRC_ICON" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$SRC_ICON" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$SRC_ICON" --out "$ICONSET/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$SRC_ICON" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Ad-hoc подпись"
codesign --force --deep --sign - "$APP"

echo "==> DMG и ZIP"
rm -f "$DIST/cleaner-tv-macos-universal.dmg" "$DIST/cleaner-tv-macos-universal.zip"
hdiutil create -volname "$APP_NAME" -srcfolder "$APP" -ov -format UDZO "$DIST/cleaner-tv-macos-universal.dmg" >/dev/null
ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/cleaner-tv-macos-universal.zip"

echo "Готово:"
echo "  $APP"
echo "  $DIST/cleaner-tv-macos-universal.dmg"
echo "  $DIST/cleaner-tv-macos-universal.zip"
