#!/bin/zsh
# 构建 Release 版本，并把 App 打成可分发的 DMG。
# 用法：Scripts/package-release.sh [输出目录，默认 dist]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

OUT_DIR="${1:-$ROOT/dist}"
DERIVED="$ROOT/build-release"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 xcodegen，请先运行：brew install xcodegen"
  exit 1
fi

echo "==> 生成工程"
xcodegen generate

echo "==> Release 构建"
xcodebuild \
  -project LookKit.xcodeproj \
  -scheme LookKit \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  build

APP="$DERIVED/Build/Products/Release/LookKit.app"
if [ ! -d "$APP" ]; then
  echo "构建失败：找不到 $APP"
  exit 1
fi

echo "==> 打包 ffmpeg 动态库"
APPEX="$APP/Contents/PlugIns/VideoPreview.appex"
rm -rf "$APPEX/Contents/Frameworks/FFmpeg" "$APPEX/Contents/Helpers" \
  "$APPEX/Contents/MacOS/ffmpeg" "$APPEX/Contents/MacOS/lib"
"$ROOT/Scripts/bundle-ffmpeg.sh" "$APP/Contents/Frameworks/LookKitPreviewKit.framework"

echo "==> 重新签名"
codesign --force --sign - --timestamp=none \
  --entitlements "$ROOT/Extensions/VideoPreview/VideoPreview.entitlements" "$APPEX"
codesign --force --sign - --timestamp=none \
  --entitlements "$ROOT/App/LookKit.entitlements" "$APP"
codesign --verify --deep --strict "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$OUT_DIR/LookKit-$VERSION.dmg"

echo "==> 生成 DMG"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/LookKit.app"
ln -s /Applications "$STAGE/Applications"

mkdir -p "$OUT_DIR"
rm -f "$DMG"
hdiutil create \
  -volname "LookKit $VERSION" \
  -srcfolder "$STAGE" \
  -ov -format UDZO \
  "$DMG" >/dev/null

echo
echo "完成：$DMG"
echo "提示：当前是 ad-hoc 签名，其他 Mac 下载后需要右键打开或执行："
echo "  xattr -dr com.apple.quarantine /Applications/LookKit.app"
