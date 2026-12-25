#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/NotchIsland.app"
BIN="$APP/Contents/MacOS/NotchIsland"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

APP_VER="${APP_VERSION:-1.2.0}"
APP_VER="${APP_VER#v}"

cat > "$APP/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>NotchIsland</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.zh-mingyu.NotchIsland</string>
    <key>CFBundleName</key>
    <string>Notch My Problem</string>
    <key>CFBundleDisplayName</key>
    <string>Notch My Problem</string>
    <key>CFBundleVersion</key>
    <string>${APP_VER}</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "Compiling NotchIsland (Swift native arm64)..."
swiftc \
  -O \
  -target arm64-apple-macosx14.0 \
  -lsqlite3 \
  -framework AppKit \
  -framework Carbon \
  -framework CoreServices \
  -framework IOKit \
  -framework LocalAuthentication \
  -framework QuartzCore \
  -framework QuickLookThumbnailing \
  -framework ServiceManagement \
  -framework SwiftUI \
  -framework ImageIO \
  -framework PDFKit \
  -framework UniformTypeIdentifiers \
  -framework WebKit \
  "$DIR/Sources/AntigravityMonitor.swift" \
  "$DIR/Sources/WorkroomManager.swift" \
  "$DIR/Sources/WorkroomWindowController.swift" \
  "$DIR/Sources/CalendarManager.swift" \
  "$DIR/Sources/CalendarViews.swift" \
  "$DIR/Sources/CalendarWindowController.swift" \
  "$DIR/Sources/NetworkMonitor.swift" \
  "$DIR/Sources/NetworkView.swift" \
  "$DIR/Sources/SmartFileManager.swift" \
  "$DIR/Sources/SmartFileViews.swift" \
  "$DIR/Sources/SmartFileWindowController.swift" \
  "$DIR/Sources/PromptVaultManager.swift" \
  "$DIR/Sources/PromptVaultViews.swift" \
  "$DIR/Sources/PromptVaultWindowController.swift" \
  "$DIR/Sources/IslandState.swift" \
  "$DIR/Sources/NotchWindowController.swift" \
  "$DIR/Sources/NotchIslandView.swift" \
  "$DIR/Sources/PieState.swift" \
  "$DIR/Sources/PieWheelView.swift" \
  "$DIR/Sources/PieWindowController.swift" \
  "$DIR/Sources/VeilState.swift" \
  "$DIR/Sources/VeilView.swift" \
  "$DIR/Sources/VeilWindowController.swift" \
  "$DIR/Sources/main.swift" \
  -o "$BIN"

# Sign BEFORE launching so macOS TCC / Accessibility identity matches the running binary
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

if [[ "${1:-}" == "--build-only" ]]; then
  echo "✅ Built $APP (version $APP_VER, skipped launch)."
  exit 0
fi

# Kill any previous instance cleanly (including legacy standalone prototypes)
pkill -x NotchIsland 2>/dev/null || true
pkill -x DeskPet 2>/dev/null || true
pkill -x PieGlass 2>/dev/null || true
pkill -x VeilGlass 2>/dev/null || true
sleep 0.3

echo "Launching NotchIsland.app..."
open "$APP"
echo "✅ NotchIsland is running! Hover top-center for Island, hold Right ⌘ / Middle Click for Radial Pie Menu."
