#!/bin/zsh
# 把 Homebrew ffmpeg 的 libav* 动态库打包进 LookKitPreviewKit.framework，
# 并把加载路径改写成框架内的相对路径，便于沙盒里的扩展直接加载。
# 用法：bundle-ffmpeg.sh /path/to/LookKitPreviewKit.framework
set -euo pipefail

FRAMEWORK="${1:?用法: bundle-ffmpeg.sh /path/to/LookKitPreviewKit.framework}"

NAME="$(basename "$FRAMEWORK" .framework)"
if [ -f "$FRAMEWORK/Versions/A/$NAME" ]; then
  BIN="$FRAMEWORK/Versions/A/$NAME"
  FRAMEWORK_ROOT="$FRAMEWORK/Versions/A"
else
  BIN="$FRAMEWORK/$NAME"
  FRAMEWORK_ROOT="$FRAMEWORK"
fi

if [ ! -f "$BIN" ]; then
  echo "找不到框架可执行文件：$BIN"
  exit 1
fi

DEST="$FRAMEWORK_ROOT/Frameworks"

# ---------- 收集 /opt/homebrew 依赖闭包 ----------
typeset -A SEEN
LIBS=()
QUEUE=()
INDEX=1

for dep in $(otool -L "$BIN" | tail -n +2 | awk '{print $1}'); do
  [[ -z "$dep" ]] && continue
  [[ "$dep" == /opt/homebrew/* ]] && QUEUE+=("$dep")
done

while (( INDEX <= ${#QUEUE} )); do
  file="${QUEUE[$INDEX]}"
  INDEX=$(( INDEX + 1 ))

  [[ -n "${SEEN[$file]:-}" ]] && continue
  [[ -e "$file" ]] || continue

  SEEN[$file]=1
  LIBS+=("$file")

  for dep in $(otool -L "$file" | tail -n +2 | awk '{print $1}'); do
    [[ -z "$dep" ]] && continue
    [[ "$dep" == /opt/homebrew/* ]] || continue
    [[ -n "${SEEN[$dep]:-}" ]] && continue
    QUEUE+=("$dep")
  done
done

if (( ${#LIBS} == 0 )); then
  echo "框架没有 Homebrew 依赖，跳过。"
  exit 0
fi

rm -rf "$DEST"
mkdir -p "$DEST"

# ---------- 复制 ----------
for lib in "${LIBS[@]}"; do
  base="${lib##*/}"
  [[ -e "$DEST/$base" ]] && continue
  cp "$lib" "$DEST/$base"
  chmod 755 "$DEST/$base"
done

# ---------- 改加载路径 ----------
rewrite_deps() {
  local file="$1"
  local prefix="$2"
  for dep in $(otool -L "$file" | tail -n +2 | awk '{print $1}'); do
    [[ "$dep" == /opt/homebrew/* ]] || continue
    local base="${dep##*/}"
    install_name_tool -change "$dep" "$prefix/$base" "$file" 2>/dev/null || true
  done
}

rewrite_deps "$BIN" "@loader_path/Frameworks"

for lib in "$DEST"/*.dylib; do
  base="${lib##*/}"
  install_name_tool -id "@loader_path/$base" "$lib"
  for dep in $(otool -L "$lib" | tail -n +2 | awk '{print $1}'); do
    [[ "$dep" == /opt/homebrew/* ]] || continue
    install_name_tool -change "$dep" "@loader_path/${dep##*/}" "$lib" 2>/dev/null || true
  done
  codesign --force --sign - --timestamp=none "$lib"
done

codesign --force --sign - --timestamp=none "$FRAMEWORK"

COUNT="$(ls "$DEST" | wc -l | tr -d ' ')"
SIZE="$(du -sh "$DEST" | awk '{print $1}')"
echo "已把 $COUNT 个 ffmpeg 动态库（$SIZE）打包进 $FRAMEWORK"
