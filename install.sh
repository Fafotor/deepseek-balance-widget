#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$ROOT/build/DeepSeekBalance.app"
APP_DST="/Applications/DeepSeekBalance.app"
PLIST="$HOME/Library/LaunchAgents/app.vibe.DeepSeekBalance.plist"

"$ROOT/build.sh"

echo "==> Stopping previous instance (if any)"
launchctl bootout "gui/$(id -u)/app.vibe.DeepSeekBalance" 2>/dev/null || true
pkill -f "/Applications/DeepSeekBalance.app/Contents/MacOS/DeepSeekBalance" 2>/dev/null || true
sleep 1

echo "==> Installing to $APP_DST"
rm -rf "$APP_DST"
ditto "$APP_SRC" "$APP_DST"
xattr -cr "$APP_DST" 2>/dev/null || true
codesign --force --sign - --entitlements "$ROOT/Widget/Resources/DeepSeekBalanceWidget.entitlements" "$APP_DST/Contents/PlugIns/DeepSeekBalanceWidget.appex" >/dev/null
codesign --force --sign - --entitlements "$ROOT/Resources/DeepSeekBalance.entitlements" "$APP_DST" >/dev/null
codesign --verify --deep --strict "$APP_DST"

echo "==> Configuring launch at login"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>app.vibe.DeepSeekBalance</string>
    <key>ProgramArguments</key>
    <array>
        <string>$APP_DST/Contents/MacOS/DeepSeekBalance</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
</dict>
</plist>
EOF
plutil -lint "$PLIST" >/dev/null

echo "==> Registering widget extension"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DST" 2>/dev/null || true
pluginkit -a "$APP_DST/Contents/PlugIns/DeepSeekBalanceWidget.appex" 2>/dev/null || true

echo "==> Launching"
launchctl bootstrap "gui/$(id -u)" "$PLIST"
sleep 2
pgrep -lf "$APP_DST/Contents/MacOS/DeepSeekBalance" >/dev/null && echo "Running ✅" || { echo "Failed to start ❌"; exit 1; }
