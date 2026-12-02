#!/bin/zsh
# 시연 영상(1920×1080, 30fps)을 한국어·영어로 build/demo-ko.mp4, build/demo-en.mp4에 만든다. ffmpeg가 필요하다.
# 앱의 실제 그리기·도구 패널 코드로 프레임을 그린다. 화면을 녹화하지 않고, 설정은 make-demo 도메인에만 쓴다.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v ffmpeg >/dev/null || { echo "ffmpeg가 필요해: brew install ffmpeg"; exit 1; }
source tools/sdk.sh

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
srcs=(${(f)"$(ls Sources/*.swift | grep -v main.swift)"})
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -framework AppKit -framework Carbon -framework ServiceManagement -framework SwiftUI \
  $srcs tools/demo/main.swift -o "$work/make-demo"
mkdir -p build
for lang in ko en; do
  SCREENINK_LANG=$lang "$work/make-demo" "build/demo-$lang.mp4" Resources/AppIcon.icns
done
echo "wrote build/demo-ko.mp4, build/demo-en.mp4"
