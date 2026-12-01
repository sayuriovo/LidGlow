#!/bin/bash
# 编译菜单栏 App，并打包成 build/LidGlow.app
set -euo pipefail
cd "$(dirname "$0")/.."

echo "编译中…"
swift build -c release --product LidGlowApp
swift build -c release --product logoctl

APP="build/LidGlow.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/LidGlowApp "$APP/Contents/MacOS/LidGlow"
# 内置命令行工具：外部触发和 Claude Code hooks 用它
cp .build/release/logoctl "$APP/Contents/MacOS/logoctl"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>LidGlow</string>
    <key>CFBundleDisplayName</key>     <string>LidGlow</string>
    <key>CFBundleIdentifier</key>      <string>app.lidglow.LidGlow</string>
    <key>CFBundleExecutable</key>      <string>LidGlow</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>0.1.0</string>
    <key>CFBundleVersion</key>         <string>1</string>
    <key>LSMinimumSystemVersion</key>  <string>14.0</string>
    <!-- 只在菜单栏显示，不出现在 Dock -->
    <key>LSUIElement</key>             <true/>
</dict>
</plist>
PLIST

# 签名：
# - 设置了环境变量 LIDGLOW_SIGN_IDENTITY 就用它（例如 "Developer ID Application: …"）
# - 否则，钥匙串里有 "Apple Development" 证书（Xcode 登录 Apple ID 后自动生成）就用它
# - 都没有就用 ad-hoc 签名。注意：ad-hoc 签名每次打包都会变，macOS 会把它当成"另一个 App"，
#   之前授予的「屏幕与系统录音」权限会失效，需要运行
#   tccutil reset ScreenCapture app.lidglow.LidGlow 后重新授权。
IDENTITY="${LIDGLOW_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
    IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"Apple Development' | sed -E 's/.*"(.*)"/\1/' || true)
fi
if [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" "$APP"
    echo "签名：使用证书（重新打包不会丢失系统权限）"
else
    codesign --force --sign - "$APP" >/dev/null 2>&1
    echo "签名：ad-hoc（重新打包后需要重新授权「屏幕与系统录音」）"
fi

echo "完成：$APP"
echo "运行：open $APP"
