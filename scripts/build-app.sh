#!/usr/bin/env bash
# 构建 Release 版并打包为 build/Satchel.app（ad-hoc 签名）。
# 用法：scripts/build-app.sh [--install]   加 --install 时复制到 /Applications 并启动。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Satchel.app"

cd "$ROOT"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Satchel"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Satchel"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[[ -f "$ROOT/Resources/AppIcon.icns" ]] && cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$APP"
echo "已生成 $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Satchel 2>/dev/null || true
  rm -rf /Applications/Satchel.app
  cp -R "$APP" /Applications/Satchel.app
  open /Applications/Satchel.app
  echo "已安装到 /Applications/Satchel.app 并启动"
fi
