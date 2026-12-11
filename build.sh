#!/bin/zsh
# VirtualLock.app をビルドする。 ./build.sh install で /Applications にもコピーする。
set -euo pipefail
cd "$(dirname "$0")"

APP=build/VirtualLock.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -parse-as-library \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/*.swift -o "$APP/Contents/MacOS/VirtualLock"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

if [[ ! -f build/AppIcon.icns ]]; then
  swift scripts/make_icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# 署名が毎回同じだと、アクセシビリティ許可が再ビルド後も残る
IDENTITY=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --deep --options runtime --sign "${IDENTITY:--}" "$APP"
echo "built: $APP (signed with ${IDENTITY:-ad-hoc})"

if [[ "${1:-}" == "install" ]]; then
  pkill -x VirtualLock 2>/dev/null || true
  rm -rf /Applications/VirtualLock.app
  cp -R "$APP" /Applications/
  echo "installed: /Applications/VirtualLock.app"
fi
