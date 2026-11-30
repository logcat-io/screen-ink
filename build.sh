#!/bin/zsh
# ScreenInk.app을 빌드한다. `./build.sh install`이면 ~/Applications에 복사까지 한다.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/ScreenInk.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Command Line Tools는 컴파일러보다 새 SDK를 기본으로 잡을 때가 있다.
# 컴파일러의 Swift major.minor로 만든 SDK 중 가장 새것을 고른다. SDKROOT를 주면 그걸 쓴다.
if [[ -z "${SDKROOT:-}" ]]; then
  compiler=$(swiftc --version 2>&1 | sed -nE 's/.*Apple Swift version ([0-9]+\.[0-9]+).*/\1/p' | head -1)
  sdk_dir="$(xcode-select -p)/SDKs"
  [[ -d "$sdk_dir" ]] || sdk_dir="$(xcode-select -p)/Platforms/MacOSX.platform/Developer/SDKs"
  for sdk in $(ls -d "$sdk_dir"/MacOSX[0-9]*.sdk 2>/dev/null | sort -V -r); do
    iface=$(ls "$sdk"/usr/lib/swift/Swift.swiftmodule/*.swiftinterface 2>/dev/null | head -1)
    [[ -n "$iface" ]] || continue
    built=$(sed -nE 's/^\/\/ swift-compiler-version: Apple Swift version ([0-9]+\.[0-9]+).*/\1/p' "$iface" | head -1)
    if [[ "$built" == "$compiler" ]]; then export SDKROOT="$sdk"; break; fi
  done
fi
echo "SDK: ${SDKROOT:-default}"

swiftc -O -swift-version 5 \
  -target "$(uname -m)-apple-macos14.0" \
  -framework AppKit -framework Carbon -framework ServiceManagement \
  Sources/*.swift -o "$APP/Contents/MacOS/ScreenInk"

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x ScreenInk 2>/dev/null || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/ScreenInk.app
  cp -R "$APP" ~/Applications/
  echo "installed ~/Applications/ScreenInk.app"
fi
