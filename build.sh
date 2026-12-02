#!/bin/zsh
# ScreenInk.app을 빌드한다. `./build.sh install`이면 ~/Applications에 복사까지 한다.
# `./build.sh sandbox`는 App Store처럼 샌드박스를 켠 확인용 앱(build/ScreenInk-sandbox.app)을 만든다.
# 확인용은 번들 ID 끝에 .sandbox를 붙여서, 설치된 앱의 설정·컨테이너와 섞이지 않는다.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/ScreenInk.app
[[ "${1:-}" == "sandbox" ]] && APP=build/ScreenInk-sandbox.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

source tools/sdk.sh

swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -framework AppKit -framework Carbon -framework ServiceManagement -framework SwiftUI \
  Sources/*.swift -o "$APP/Contents/MacOS/ScreenInk"

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
if [[ "${1:-}" == "sandbox" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier io.logcat.screenink.sandbox" "$APP/Contents/Info.plist"
  codesign --force --sign - --entitlements ScreenInk.entitlements "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "built $APP"

if [[ "${1:-}" == "install" ]]; then
  mkdir -p ~/Applications
  # 복사·검증에 실패해도 실행 중인 기존 앱은 그대로 둔다.
  stage=$(mktemp -d "$HOME/Applications/.screenink-install.XXXXXX")
  destination="$HOME/Applications/ScreenInk.app"
  cleanup_install() {
    if [[ -d "$stage/previous.app" && ! -e "$destination" ]]; then
      mv "$stage/previous.app" "$destination"
    fi
    rm -rf "$stage"
  }
  trap cleanup_install EXIT
  cp -R "$APP" "$stage/ScreenInk.app"
  codesign --verify --deep --strict "$stage/ScreenInk.app"
  pkill -x ScreenInk 2>/dev/null || true
  if [[ -e "$destination" ]]; then mv "$destination" "$stage/previous.app"; fi
  mv "$stage/ScreenInk.app" "$destination"
  echo "installed ~/Applications/ScreenInk.app"
fi
