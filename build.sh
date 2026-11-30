#!/bin/zsh
# ScreenInk.app을 빌드한다. `./build.sh install`이면 ~/Applications에 복사까지 한다.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/ScreenInk.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

source tools/sdk.sh

swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -framework AppKit -framework Carbon -framework ServiceManagement -framework SwiftUI \
  Sources/*.swift -o "$APP/Contents/MacOS/ScreenInk"

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x ScreenInk 2>/dev/null || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/ScreenInk.app
  cp -R "$APP" ~/Applications/
  echo "installed ~/Applications/ScreenInk.app"
fi
