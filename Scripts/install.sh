#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 xcodegen，请先运行：brew install xcodegen"
  exit 1
fi

echo "==> 生成 Xcode 工程"
xcodegen generate

echo "==> 构建"
xcodebuild \
  -project LookKit.xcodeproj \
  -scheme LookKit \
  -configuration Debug \
  -derivedDataPath build \
  build

APP="build/Build/Products/Debug/LookKit.app"
if [ ! -d "$APP" ]; then
  echo "构建失败：找不到 $APP"
  exit 1
fi

echo "==> 安装到 /Applications"
APPEX="$APP/Contents/PlugIns/VideoPreview.appex"
rm -rf "$APPEX/Contents/Frameworks/FFmpeg" "$APPEX/Contents/Helpers" \
  "$APPEX/Contents/MacOS/ffmpeg" "$APPEX/Contents/MacOS/lib"
"$ROOT/Scripts/bundle-ffmpeg.sh" "$APP/Contents/Frameworks/LookKitPreviewKit.framework"
codesign --force --sign - --timestamp=none \
  --entitlements "$ROOT/Extensions/VideoPreview/VideoPreview.entitlements" "$APPEX"
codesign --force --sign - --timestamp=none \
  --entitlements "$ROOT/App/LookKit.entitlements" "$APP"
codesign --verify --deep --strict "$APP"

rm -rf /Applications/LookKit.app
ditto "$APP" /Applications/LookKit.app
xattr -dr com.apple.quarantine /Applications/LookKit.app 2>/dev/null || true

# 注册扩展声明的文件类型（gradle / properties / sql 等），否则 Quick Look 拿不到这些 UTI。
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f /Applications/LookKit.app >/dev/null 2>&1 || true

echo "==> 启动一次以注册扩展"
open /Applications/LookKit.app

for _ in {1..40}; do
  if pluginkit -m -p com.apple.quicklook.preview 2>/dev/null | grep -q 'dev.lookkit.LookKit.MarkdownPreview'; then
    break
  fi
  sleep 0.25
done

pluginkit -e use -i dev.lookkit.LookKit.MarkdownPreview 2>/dev/null || true
pluginkit -e use -i dev.lookkit.LookKit.FolderPreview 2>/dev/null || true
pluginkit -e use -i dev.lookkit.LookKit.ArchivePreview 2>/dev/null || true
pluginkit -e use -i dev.lookkit.LookKit.VideoPreview 2>/dev/null || true

echo
echo "==> 已注册的 LookKit 扩展"
pluginkit -m -p com.apple.quicklook.preview 2>/dev/null | grep -i lookkit || {
  echo "扩展尚未注册。请到 系统设置 → 通用 → 登录项与扩展 → 快速查看 手动开启。"
}

echo
echo "完成。测试："
echo "  qlmanage -r && qlmanage -r cache && killall Finder"
echo "  然后在 Finder 中选中 .md 文件或文件夹按空格。"
