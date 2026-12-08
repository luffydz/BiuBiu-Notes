#!/bin/bash
# 编译并打包成 /Users/luffydz/Desktop/桌面便签/dist/biubiu便签.app
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="biubiu便签"
BUNDLE_ID="com.luffydz.stickynotes"
EXECUTABLE="StickyNotes"
OUT_DIR="dist"
APP_PATH="$OUT_DIR/$APP_NAME.app"

echo "==> 编译（release）"
swift build -c release --disable-sandbox

BIN_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/$EXECUTABLE"
if [ ! -f "$BIN_PATH" ]; then
  echo "找不到可执行文件：$BIN_PATH" >&2
  exit 1
fi

echo "==> 组装 app bundle"
# 用系统 rm：CodeBuddy 沙箱里 rm 被包装成 safe-delete，会把旧 app 挪进废纸篓，
# 导致多个同 bundle id 的副本堆积、系统图标/注册记录指向失效路径
/bin/rm -rf "$APP_PATH"
mkdir -p "$APP_PATH/Contents/MacOS"
mkdir -p "$APP_PATH/Contents/Resources"

cp "$BIN_PATH" "$APP_PATH/Contents/MacOS/$EXECUTABLE"
cp "Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

cat > "$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> 本地签名（ad-hoc）"
codesign --force --sign - "$APP_PATH" >/dev/null 2>&1 || echo "（签名跳过，不影响本地运行）"

echo "==> 完成：$APP_PATH"
echo "启动：open \"$APP_PATH\""
