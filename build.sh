#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${1:-$SCRIPT_DIR/build}"
ARCH="${2:-$(uname -m)}"
APP_NAME="XCOM-Mac"
APP_BUNDLE="$OUT_DIR/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
BUILD_TMP="$(mktemp -d)"
trap 'rm -rf "$BUILD_TMP"' EXIT

mkdir -p "$MACOS_DIR" "$RES_DIR"

echo ">>> 1. 编译 ${APP_NAME} (${ARCH})..."
(
    cd "$SCRIPT_DIR"
    swiftc \
        -O \
        -target "${ARCH}-apple-macosx13.0" \
        -import-objc-header "Sources/SerialBridge.h" \
        -framework AppKit \
        -framework SwiftUI \
        -framework IOKit \
        -framework UniformTypeIdentifiers \
        "Sources/SerialEngine.swift" \
        "Sources/SerialViewModel.swift" \
        "Sources/SerialLogView.swift" \
        "Sources/XCOMApp.swift" \
        -o "$MACOS_DIR/$APP_NAME"
)

echo ">>> 2. 生成应用图标 AppIcon.icns..."
ICONSET="$BUILD_TMP/AppIcon.iconset"
(
    cd "$SCRIPT_DIR"
    swift "make_icon.swift" "$ICONSET"
)
iconutil -c icns "$ICONSET" -o "$RES_DIR/AppIcon.icns"

echo ">>> 3. 写入 Info.plist..."
cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>XCOM-Mac 串口助手</string>
    <key>CFBundleExecutable</key>
    <string>XCOM-Mac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.r-0xy.xcom-mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>XCOM-Mac</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo ">>> 4. 本地 Ad-Hoc 签名..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo ">>> 编译打包完成：$APP_BUNDLE"
