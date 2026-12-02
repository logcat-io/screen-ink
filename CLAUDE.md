# ScreenInk

macOS 메뉴 막대 화면 주석 앱. Swift/AppKit(+SwiftUI 설정 패널)을 Xcode 없이 `swiftc`로 빌드한다.

## 설치해 달라는 요청을 받았을 때

1. 저장소 루트에서 `./install.sh`를 실행한다. 클론 전이면 `curl -fsSL https://raw.githubusercontent.com/logcat-io/screen-ink/main/install.sh | bash`.
2. "Xcode Command Line Tools가 없다"로 멈추면, 화면에 뜬 설치 창에서 '설치'를 눌러 달라고 사람에게 말하고, 끝났다고 하면 1을 다시 돌린다. `sudo`나 다른 설치 방법으로 우회하지 않는다.
3. 성공 확인: `~/Applications/ScreenInk.app`이 있고 `pgrep -x ScreenInk`가 프로세스를 돌려주면 된다. 사람에게 메뉴 막대에 화살표 획 아이콘이 생겼는지 물어본다.
4. macOS 14 미만이면 설치할 수 없다고 알린다.

업데이트는 같은 명령을 다시 실행한다. 제거는 `./install.sh --uninstall`.

## 개발

- 빌드: `./build.sh`, 설치까지: `./build.sh install`. `tools/sdk.sh`가 컴파일러에 맞는 SDK를 고른다.
- 앱 서명은 ad-hoc. 배포용 서명·공증은 없다. `./build.sh sandbox`는 App Store용 샌드박스 권한(`ScreenInk.entitlements`)을 켠 확인용 앱을 만든다.
- 기능과 단축키 설명은 README.md(한국어)가 기준이고 README.en.md가 영어판이다. 동작을 바꾸면 둘 다 고친다.
- 앱 화면 글자는 한국어·영어 두 벌이다. 새 문구는 `L("한국어", "English")`로 쓴다(Sources/L10n.swift). 영어판 README는 영어 UI 라벨을 그대로 쓴다.
- 다른 앱의 이름·문구·고유 조작을 그대로 따라 하지 않는다. 기능 이름과 기본 조작은 이 앱 고유의 것으로 정한다.
