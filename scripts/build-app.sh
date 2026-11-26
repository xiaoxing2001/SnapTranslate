#!/usr/bin/env bash
# 一条命令把 SnapTranslate 打包成可以发给别人的 .app 和 zip。
#
# 用法：
#   scripts/build-app.sh                      # 本机架构 + ad-hoc 签名
#   UNIVERSAL=1 scripts/build-app.sh          # Apple 芯片 + Intel 通用二进制
#   SIGN_IDENTITY="Developer ID Application: 你的名字 (TEAMID)" scripts/build-app.sh
#
# 产物：
#   dist/截图翻译.app
#   dist/SnapTranslate-<版本>-macos.zip

set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="截图翻译"
APP_DIR="dist/${APP_NAME}.app"
UNIVERSAL="${UNIVERSAL:-0}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"   # 默认 ad-hoc 签名

if [[ "$UNIVERSAL" == "1" ]]; then
  echo "==> 编译通用二进制（arm64 + x86_64）"
  swift build -c release --arch arm64 --arch x86_64
  # 多架构构建的产物落在 .build/out/Products/Release（单架构在 .build/release）
  PRODUCTS=".build/out/Products/Release"
else
  echo "==> 编译本机架构"
  swift build -c release
  PRODUCTS=".build/release"
fi

BIN="${PRODUCTS}/SnapTranslate"
RES_BUNDLE="${PRODUCTS}/SnapTranslate_SnapTranslate.bundle"

if [[ ! -f "$BIN" ]]; then
  echo "错误：找不到可执行文件 $BIN" >&2
  exit 1
fi
if [[ ! -d "$RES_BUNDLE/Contents/Resources/katex" ]]; then
  echo "错误：找不到 KaTeX 资源包 $RES_BUNDLE" >&2
  exit 1
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" App/Info.plist)

echo "==> 组装 ${APP_DIR}（版本 ${VERSION}）"
rm -rf "$APP_DIR"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "$BIN" "${APP_DIR}/Contents/MacOS/SnapTranslate"
cp App/Info.plist "${APP_DIR}/Contents/Info.plist"

# KaTeX 的 JS/CSS/字体必须一起打进 app，否则公式无法渲染
cp -R "${RES_BUNDLE}/Contents/Resources/katex" "${APP_DIR}/Contents/Resources/katex"

# 分发时保留许可文本（MIT 要求随附版权声明）
[[ -f LICENSE ]] && cp LICENSE "${APP_DIR}/Contents/Resources/LICENSE.txt"
[[ -f THIRD_PARTY_NOTICES.md ]] && cp THIRD_PARTY_NOTICES.md "${APP_DIR}/Contents/Resources/THIRD_PARTY_NOTICES.txt"

echo "==> 签名：${SIGN_IDENTITY}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$APP_DIR"
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --deep --strict "$APP_DIR"
echo "    签名校验通过"

ZIP="dist/SnapTranslate-${VERSION}-macos.zip"
rm -f "$ZIP"
# --keepParent 保留 .app 目录层级，ditto 会一并保留签名相关的扩展属性
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP"

echo
echo "完成："
echo "  应用     $APP_DIR"
echo "  压缩包   ${ZIP}（$(du -h "$ZIP" | cut -f1 | tr -d ' ')）"
echo -n "  架构     "
lipo -info "${APP_DIR}/Contents/MacOS/SnapTranslate" | sed 's/.*are: //'

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  cat <<'EOF'

注意：ad-hoc 签名没有经过 Apple 公证。别人从网上下载后，第一次打开需要
右键 → 打开 → 再点「打开」。想让用户双击就能开，需要 Developer ID 签名
并公证（每年 99 美元的 Apple Developer Program）。
EOF
fi
