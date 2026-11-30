#!/bin/zsh
# Resources/AppIcon.icns와 Resources/logo.png를 다시 만든다. 로고를 고친 뒤에만 실행하면 된다.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/sdk.sh

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 -framework AppKit tools/icon/main.swift Sources/LogoMark.swift -o "$work/make-icon"
mkdir -p Resources
"$work/make-icon" "$work/AppIcon.iconset" Resources/logo.png
iconutil -c icns "$work/AppIcon.iconset" -o Resources/AppIcon.icns
echo "wrote Resources/AppIcon.icns, Resources/logo.png"
