#!/usr/bin/env bash
# 编译 GLB Viewer.app（原生 WKWebView 外壳，无依赖、无需服务）
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VIEWER="$(dirname "$HERE")"
DIST="$VIEWER/dist"
APP="$DIST/GLB Viewer.app"
ARCH="$(uname -m)"
TARGET="$ARCH-apple-macos13.0"

echo "▶ 清理 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web/vendor"

echo "▶ 收集前端资源"
cp "$VIEWER/index.html" "$VIEWER/style.css" "$APP/Contents/Resources/web/"
cp "$VIEWER/vendor/"* "$APP/Contents/Resources/web/vendor/"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>              <string>GLB Viewer</string>
  <key>CFBundleDisplayName</key>       <string>GLB 画廊</string>
  <key>CFBundleExecutable</key>        <string>GLBViewer</string>
  <key>CFBundleIdentifier</key>        <string>local.piforma.glbviewer</string>
  <key>CFBundlePackageType</key>       <string>APPL</string>
  <key>CFBundleIconFile</key>          <string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key>           <string>1</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key>    <string>13.0</string>
  <key>LSApplicationCategoryType</key> <string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key>   <true/>
  <key>NSPrincipalClass</key>          <string>NSApplication</string>
  <key>NSSupportsAutomaticTermination</key><true/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>      <string>glTF Binary Model</string>
      <key>CFBundleTypeRole</key>      <string>Viewer</string>
      <key>LSHandlerRank</key>         <string>Alternate</string>
      <key>LSItemContentTypes</key>
      <array><string>org.khronos.glb</string><string>public.3d-content</string></array>
      <key>CFBundleTypeExtensions</key><array><string>glb</string><string>gltf</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

echo "▶ 生成图标"
swift "$HERE/make-icon.swift" "$APP/Contents/Resources/AppIcon.icns" | sed 's/^/  /'

echo "▶ 编译 Swift (${TARGET})"
swiftc -O -swift-version 5 -target "${TARGET}" \
  -framework Cocoa -framework WebKit \
  -o "$APP/Contents/MacOS/GLBViewer" "$HERE/app.swift"

echo "▶ 临时签名"
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 || echo "  (跳过签名)"

SIZE=$(du -sh "$APP" | cut -f1)
echo "✓ $APP  ($SIZE)"
echo
echo "  双击打开，或: open -a \"$APP\" \"$VIEWER/../GameAssets\""
echo "  加一个入口到 /Applications: ln -s \"$APP\" ~/Applications/"
