#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
APP="$BUILD/DeepSeekBalance.app"
RES="$ROOT/Resources"

rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Compiling Swift sources"
swiftc \
  -O \
  -parse-as-library \
  -swift-version 5 \
  -target arm64-apple-macos14.0 \
  -framework SwiftUI \
  -framework AppKit \
  -framework Security \
  -framework Combine \
  -framework WidgetKit \
  -o "$APP/Contents/MacOS/DeepSeekBalance" \
  "$ROOT"/Sources/*.swift

echo "==> Building Info.plist"
cp "$RES/Info.plist" "$APP/Contents/Info.plist"

echo "==> Building WidgetKit extension"
APPEX="$APP/Contents/PlugIns/DeepSeekBalanceWidget.appex"
mkdir -p "$APPEX/Contents/MacOS"
swiftc \
  -O \
  -parse-as-library \
  -application-extension \
  -swift-version 5 \
  -target arm64-apple-macos14.0 \
  -framework WidgetKit \
  -framework SwiftUI \
  -framework Foundation \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -o "$APPEX/Contents/MacOS/DeepSeekBalanceWidget" \
  "$ROOT"/Widget/Sources/*.swift
cp "$ROOT/Widget/Resources/Info.plist" "$APPEX/Contents/Info.plist"
xattr -cr "$APPEX" 2>/dev/null || true
codesign --force --sign - --entitlements "$ROOT/Widget/Resources/DeepSeekBalanceWidget.entitlements" "$APPEX" >/dev/null

echo "==> Building app icon"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
swift "$ROOT/Scripts/make_icon.swift" "$BUILD/icon_1024.png"
for spec in "16 16x16" "32 16x16@2x" "32 32x32" "64 32x32@2x" "128 128x128" "256 128x128@2x" "256 256x256" "512 256x256@2x" "512 512x512" "1024 512x512@2x"; do
  set -- $spec
  sips -z "$1" "$1" "$BUILD/icon_1024.png" --out "$ICONSET/icon_$2.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Signing (ad-hoc)"
xattr -cr "$APP" 2>/dev/null || true
codesign --force --sign - --entitlements "$RES/DeepSeekBalance.entitlements" "$APP" >/dev/null

echo "==> Built: $APP"
