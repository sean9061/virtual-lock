#!/bin/zsh
# README 用のスクリーンショット（docs/screenshot-en.png, docs/screenshot-ja.png）を作る。
# -D SCREENSHOTS を付けた撮影専用ビルドを使う。このビルドは入力を監視せず、画面の状態だけを再現する。
set -euo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d)
APP="$TMP/VirtualLock.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -parse-as-library -D SCREENSHOTS \
  -target "$(uname -m)-apple-macos14.0" \
  Sources/*.swift -o "$APP/Contents/MacOS/VirtualLock"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
[[ -f build/AppIcon.icns ]] && cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# 本物の設定に触れないよう、撮影用ビルドは別の識別子にする
plutil -replace CFBundleIdentifier -string io.github.sean9061.VirtualLock.screenshots "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" 2>/dev/null

# capture <lang> <state> <mode> <out.png>
capture() {
  "$APP/Contents/MacOS/VirtualLock" \
    -AppleLanguages "($1)" -ScreenshotState "$2" -gestureMode "$3" \
    -passphrase open123 -cornerSequence TL,TR,BR -graceSeconds 5 -gestureTimeout 6 \
    -moveTolerance 40 -keepAwake YES -playSound YES -practiceMode NO \
    >/dev/null 2>&1 &
  local pid=$!
  sleep 2.5
  local wid=$(swift scripts/window_id.swift $pid)
  screencapture -x -l "$wid" "$4"
  kill $pid
  wait $pid 2>/dev/null || true
}

for lang in en ja; do
  capture $lang off corners "$TMP/$lang-off.png"
  capture $lang armed keys "$TMP/$lang-on.png"
  swift scripts/compose_screenshot.swift "docs/screenshot-$lang.png" "$TMP/$lang-off.png" "$TMP/$lang-on.png"
  echo "wrote docs/screenshot-$lang.png"
done
rm -rf "$TMP"
