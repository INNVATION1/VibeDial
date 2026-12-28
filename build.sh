#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/VibeDial.app"
BIN="$APP/Contents/MacOS/VibeDial"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>VibeDial</string>
    <key>CFBundleIdentifier</key>
    <string>dev.vibedial.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>VibeDial</string>
    <key>CFBundleDisplayName</key>
    <string>VibeDial</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

swiftc -O \
    -parse-as-library \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework QuartzCore \
    -framework IOKit \
    -framework ApplicationServices \
    -framework Carbon \
    -framework ServiceManagement \
    "$ROOT/Sources/Config.swift" \
    "$ROOT/Sources/HardwareProvider.swift" \
    "$ROOT/Sources/HIDDebugDumper.swift" \
    "$ROOT/Sources/TEAProtocol.swift" \
    "$ROOT/Sources/AU05HIDManager.swift" \
    "$ROOT/Sources/IDEAdapter.swift" \
    "$ROOT/Sources/AntigravityAX.swift" \
    "$ROOT/Sources/HUDOverlay.swift" \
    "$ROOT/Sources/VoiceDictationCoordinator.swift" \
    "$ROOT/Sources/HistoryScrollEngine.swift" \
    "$ROOT/Sources/SpatialMenuNavigator.swift" \
    "$ROOT/Sources/Controller.swift" \
    "$ROOT/Sources/OnboardingWindow.swift" \
    "$ROOT/Sources/SettingsWindow.swift" \
    "$ROOT/Sources/App.swift" \
    -o "$BIN"

codesign --force --deep --sign - --identifier dev.vibedial.app "$APP"
echo "Built: $APP"
