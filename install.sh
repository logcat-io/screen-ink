#!/bin/bash
# ScreenInk 설치 스크립트. 소스를 이 맥에서 빌드해 ~/Applications/ScreenInk.app 에 넣는다.
#
#   클론한 폴더에서:   ./install.sh
#   한 줄로:           curl -fsSL https://raw.githubusercontent.com/logcat-io/screen-ink/main/install.sh | bash
#   지우기:            ./install.sh --uninstall
#
# 애플 개발자 서명 없이 이 맥에서 직접 빌드하고 ad-hoc 서명한다. 인터넷에서 받은 앱이 아니라서
# Gatekeeper 경고 없이 열린다. sudo는 쓰지 않는다.
set -euo pipefail

REPO_URL="https://github.com/logcat-io/screen-ink.git"
SRC_DIR="${SCREEN_INK_DIR:-$HOME/.screen-ink}"
APP="$HOME/Applications/ScreenInk.app"

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[31m오류:\033[0m %s\n' "$*" >&2; exit 1; }

if [[ "${1:-}" == "--uninstall" ]]; then
  say "ScreenInk를 끄고 지운다"
  pkill -x ScreenInk 2>/dev/null || true
  rm -rf "$APP"
  defaults delete io.logcat.screenink 2>/dev/null || true
  say "지웠다. 로그인 시 실행을 켜 뒀다면 시스템 설정 → 일반 → 로그인 항목에서도 ScreenInk를 빼 줘."
  [[ -d "$SRC_DIR" ]] && say "소스 폴더 $SRC_DIR 는 남겨 뒀다. 필요 없으면 직접 지워."
  exit 0
fi

# 1. macOS 14 이상
[[ "$(uname)" == "Darwin" ]] || fail "macOS 전용 앱이다."
major=$(sw_vers -productVersion | cut -d. -f1)
(( major >= 14 )) || fail "macOS 14(Sonoma) 이상이 필요하다. 지금은 $(sw_vers -productVersion)."

# 2. Command Line Tools (swiftc). Xcode 앱은 없어도 된다.
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1; then
  say "Xcode Command Line Tools가 없다. 설치 창을 띄운다."
  xcode-select --install 2>/dev/null || true
  fail "설치 창에서 '설치'를 눌러 끝낸 다음 이 스크립트를 다시 실행해 줘."
fi

# 3. 소스: 클론한 폴더 안에서 돌리면 그 폴더를, 아니면 $SRC_DIR 에 받아 쓴다.
here=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [[ -n "$here" && -f "$here/build.sh" && -d "$here/Sources" ]]; then
  src="$here"
else
  command -v git >/dev/null 2>&1 || fail "git이 없다. Command Line Tools 설치가 끝났는지 확인해 줘."
  if [[ -d "$SRC_DIR/.git" ]]; then
    say "소스 업데이트: $SRC_DIR"
    git -C "$SRC_DIR" pull --ff-only
  else
    say "소스 받기: $SRC_DIR"
    git clone --depth 1 "$REPO_URL" "$SRC_DIR"
  fi
  src="$SRC_DIR"
fi

# 4. 빌드하고 ~/Applications 에 설치 (실행 중이면 끄고 바꾼다)
say "빌드 ($(uname -m))"
cd "$src"
./build.sh install

# 5. 실행
open "$APP"
say "설치 끝: $APP"
cat <<'EOF'

  메뉴 막대에 화살표 획 아이콘이 생겼으면 성공이야. (Dock에는 안 뜬다)

  ⌃⌥D          그리기 시작 / 끝 (그리는 중엔 Esc로도 나간다)
  ⌃⌥P          그림 고정: 그림은 화면에 남기고 클릭은 아래 앱으로 (⌃ 누른 채 그리기)
  ⌃⌥H          커서 링 (그리기 꺼져 있어도 보인다)
  아이콘 우클릭    설정 패널 (레이저 꾸미기, 팔레트, 단축키, 로그인 시 실행)

  업데이트는 이 스크립트를 다시 실행하면 된다. 지우기: install.sh --uninstall
EOF
