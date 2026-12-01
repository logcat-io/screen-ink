# ScreenInk 1차 버그·사용성 감사

2026-12-01 · 기준 `2be86f5` → `codex/bugs`의 `042076c`.

판매 전 우선순위는 드래그 중 크래시 제거, 전역 단축키 복구, 설치 실패 시 기존 앱 보존이다. P0는 찾지 못했다. 아래 줄 번호는 Codex 수정 파일은 `042076c`, Claude 소유 파일은 기준 커밋을 가리킨다. Claude 브랜치의 수정 완료 보고는 직접 검증한 결과와 구분했다.

`Sources/*.swift`, `build.sh`, `install.sh`, `tools/`, `Info.plist`, README의 기능 계약을 읽었다. 실행 중인 ScreenInk, 실제 사용자 설정, Applications 폴더는 변경하지 않았다. 서브에이전트와 앱 UI 자동화는 쓰지 않았다.

## 확인한 결함과 수정

### [P1] 이동 중 지우기 후 드래그하면 크래시

- 위치: `Sources/CanvasView.swift:296`, `:728`.
- 재현: 사각형을 이동 도구로 잡고 마우스를 누른 채 전체 지우기, 이어서 드래그. `handIndex`는 남는데 `items`가 비어 `items[i]`에서 범위를 벗어난다. undo/redo로 배열 길이가 줄어도 같은 경계가 있다.
- 영향: 앱 종료와 메모리에만 있던 그림 소실.
- 증거: 격리 하네스 `hand-clear`가 signal 5로 종료, `Fatal error: Index out of range` 출력.
- 상태: 수정됨(Claude `c826d42`, 완료 메시지 기준). Codex worktree에서는 Claude 파일이라 미수정. Claude는 gesture 초기화와 인덱스 가드 및 수정 전후 하네스 통과를 보고했다. 해당 diff·수정 후 실행은 2차 교차 리뷰 대상이다.

### [P2] 그리는 도중 지운 획이 마우스를 놓으면 돌아옴

- 위치: `Sources/CanvasView.swift:308`, `:728`.
- 재현: 펜으로 누르고 끌기 → `clearAll()` → mouseUp. 지우기에서 `current`와 `currentTimes`를 비우지 않아 mouseUp이 획을 다시 추가한다.
- 영향: 사용자가 지운 그림을 다시 노출한다. 레이저 진행 중 상태도 함께 취소해야 한다.
- 증거: 하네스 `clear-stroke`에서 지운 뒤 `items.isEmpty` 검증 실패(signal 5).
- 상태: 수정됨(Claude `c826d42`, 완료 메시지 기준). Codex worktree에서는 Claude 파일이라 미수정. 수정 후 독립 검증은 아직 하지 않았다.

### [P1] 단축키 녹화 창에서 다른 앱으로 이동하면 전역 단축키가 풀린 채 남음

- 위치: `Sources/ShortcutsWindow.swift:230`.
- 재현 조건: 녹화 시작 후 창의 first responder를 바꾸지 않고 다른 창/앱으로 포커스를 이동한다. 기존 코드는 버튼의 `resignFirstResponder`와 창 닫기만 처리했다. 창이 key 지위를 잃는 것과 first responder 교체는 별개다.
- 영향: `Shortcuts.isRecording`이 true인 동안 그리기·고스트·헤일로 전역 키가 등록되지 않는다.
- 수정: `windowDidResignKey`에서 녹화를 중단한다. `544b1cd`.
- 검증: 창을 화면에 표시하지 않는 하네스에서 녹화 시작 → delegate 포커스 이탈 통지 → `isRecording == false` 통과. 실제 앱 간 클릭·복귀는 미확인.

### [P1] 전역 단축키 충돌을 UI에서 알 수 없음

- 위치: `Sources/HotKey.swift:19`, `Sources/AppController.swift:56`, `Sources/ShortcutsWindow.swift:219`.
- 재현: 다른 등록자가 같은 키를 선점한 상태에서 등록한다. 기존 코드는 실패를 로그에만 쓰고 핸들러 등록 성공 여부를 호출자에게 전달하지 않았다. 이벤트 핸들러 설치 실패도 무시했다.
- 영향: 설정 창에는 키가 지정된 것으로 보이지만 동작하지 않는다.
- 수정: OSStatus 반환, 성공한 핸들러만 보관, 단축키 창과 상태 아이콘 툴팁에 실패 표시. 재등록 때 ID를 재사용하지 않아 이미 큐에 들어온 이전 이벤트가 다른 동작을 호출하지 않게 했다. `544b1cd`.
- 검증: 격리 프로세스에서 수정 키 4개+F20을 임시 선점한 뒤 중복 등록하면 `-9878` 반환. 선점 해제 뒤 등록 성공, 실패한 ID·재등록 전 ID의 `fire`는 무동작, 현재 ID는 실행됨을 검증했다. 테스트 종료 전 등록을 해제했다. 실제 경쟁 앱 및 UI 메시지 육안 확인은 미실행.

### [P2] 저장된 굵기·반지름·레이저 수치를 검증하지 않음

- 위치: `Sources/Settings.swift:68`, `:75`, `:88`.
- 재현: 별도 defaults 도메인에 width=Infinity, eraserRadius=-20, flashlightRadius=99999를 넣고 초기화한다. 일반 UI는 이 값을 만들지 않지만 손상·수동 변경된 설정을 읽는 경계다.
- 영향: 비정상 렌더링 값이 들어가며 width를 Int로 바꾸는 UI에서는 크래시 가능. 기존 fade 범위 제한도 비유한 수를 명시적으로 처리하지 않았다.
- 수정: 유한 수 검증 후 문서·UI의 범위로 제한하고 비유한 값은 기본값을 쓴다. 테스트용 UserDefaults 주입을 허용했다. `59eb641`.
- 검증: 수정 전 범위 검증 실패(signal 5). 수정 후 width=4, eraserRadius=4, flashlightRadius=800 및 범위 검증 통과. 실제 사용자 도메인은 읽거나 변경하지 않았다.

### [P1] 설치 복사 실패 전에 기존 앱을 삭제함

- 위치: `build.sh:22`.
- 재현 조건: 이전 앱이 설치된 상태에서 새 앱 복사가 공간 부족·I/O 오류로 실패한다. 기존 순서는 종료 → 기존 앱 삭제 → 복사였다.
- 영향: 업데이트 실패 후 사용할 앱까지 잃는다.
- 수정: Applications 안의 임시 디렉터리로 먼저 복사·서명을 검증한 뒤 교체한다. 교체 중 실패하면 기존 번들을 복구하고, 복구 자체가 실패하면 백업을 삭제하지 않는다. `c60f486`.
- 검증: 정적 경로 검토, zsh 구문 검사, 일반 `./build.sh` 통과. 설치 실행은 요청에서 금지했으므로 디스크 부족·rename 실패·복구는 **미확인**이다. 앱을 종료한 뒤 실패하는 경우 프로세스 자동 재시작까지 보장하지 않는다.

### [P1] Xcode 경로에 공백이 있으면 SDK 탐색 실패

- 위치: `tools/sdk.sh:7`.
- 재현: `xcode-select -p`가 `Xcode Test.app/Contents/Developer`처럼 공백을 포함한다. 기존 `for sdk in $(ls ...)`가 경로를 쪼갠다.
- 영향: 유효한 SDK가 있어도 설치·빌드가 실패한다.
- 수정: 경로를 줄 단위로 읽는다. `c60f486`.
- 검증: 임시 가짜 Xcode·SDK·swiftc를 사용해 기존 스크립트 종료 코드 1, 수정 스크립트 0 및 정확한 SDKROOT를 확인했다. 실제 CLT SDK를 이용한 앱 빌드도 통과했다.

### [P2] 첫 텍스트 편집 중 내보내기에서 그림 없음으로 판정

- 위치: `Sources/AppController.swift:341`, `Sources/CanvasView.swift:814`, `:822`.
- 재현 조건: 기존 items가 없고 텍스트 편집기만 있는 동안 저장 함수를 호출한다. 캔버스는 items 검사 후 render 안에서 commitText를 하며, 컨트롤러는 저장 전에 빈 캔버스를 제외한다.
- 영향: 아직 확정하지 않은 첫 텍스트를 저장하지 않는다. 일반 UI 포커스 이동이 먼저 commit하는 경로에서는 드러나지 않을 수 있다.
- 수정: 컨트롤러가 필터 전에 텍스트를 확정하도록 보완했다. `544b1cd`. Canvas의 직접 copy/save 경로는 Claude 파일이라 미수정, commitText를 빈 배열 검사 앞으로 옮기도록 전달했다.
- 검증: 코드 경로 확인·빌드. 실제 파일 저장은 미실행.

### [P2] 로그인 항목 승인 대기 상태를 안내하지 않음

- 위치: `Sources/AppController.swift:347`, `:398`.
- 재현 조건: SMAppService 상태가 requiresApproval. 기존 코드는 enabled가 아니면 register를 반복하며 승인 위치를 알려 주지 않았다. 에러 경고창은 오버레이보다 낮은 기본 레벨이었다.
- 영향: 체크가 안 켜지는 원인을 알기 어렵고 그리는 중의 경고를 못 볼 수 있다.
- 수정: 승인 대기면 시스템 설정을 열고, 새 등록 후 승인 대기면 안내한다. 경고창을 보이는 오버레이 위에 둔다. `544b1cd`.
- 검증: 빌드·상태 분기 검토. 실제 등록·해제·시스템 설정 열기는 미실행.

### [P2] 이미 열린 색·단축키 창이 모드 전환 후 오버레이 아래에 남음

- 위치: `Sources/AppController.swift:172`, `:381`, `:390`.
- 재현 조건: 대기 중 편집 창을 연 뒤 그리기를 시작한다. 기존 코드는 창을 열 때만 레벨을 정했다. 고스트 모드에서 편집 창을 열어도 drawing=false라 normal 레벨이었다.
- 영향: 주석이나 화이트보드가 창을 덮어 설정 작업을 방해한다.
- 수정: 모드·가시성 전환 및 창 열기에서 레벨과 Spaces 동작을 함께 갱신한다. `042076c`.
- 검증: 빌드·상태 분기 검토. 다중 모니터·전체 화면·Spaces 실동작은 미확인.

## Claude 소유 파일의 추가 결함

### [P2] Shift 비율 고정을 쓰고 나면 손전등이 켜질 수 있음

- 위치: `Sources/CanvasView.swift:272`, `:688`.
- 재현 조건: 마우스를 누른 뒤 Shift를 눌러 도형을 고정하고, 계속 끈 다음 Shift를 먼저 놓는다. flagsChanged가 shiftTap=true로 만들며 mouseDragged는 이를 취소하지 않는다.
- 영향: 비율 고정 동작에 손전등 토글이 섞인다.
- 상태: Claude 파일이라 미수정, 메시지 전달. 마우스 버튼을 누른 상태의 Shift를 tap 후보에서 제외하고 drag에서도 취소하도록 제안. 코드 경로 확인, 실입력은 미확인.

### [P2] 도구 패널 +/-가 지우개·손전등에서도 펜 굵기만 바꿈

- 위치: `Sources/Windows.swift:155`, `:158`; 비교 `Sources/CanvasView.swift:557` 인근 adjustSize.
- 재현: 지우개나 손전등 상태에서 패널의 +/-를 누른다.
- 영향: 키보드·스크롤과 달리 현재 도구 크기는 바뀌지 않는다. 펜에서도 키보드의 가변 step과 패널의 1pt step이 다르다.
- 상태: Claude 파일이라 미수정. 같은 adjustSize 경로를 사용하도록 제안·전달. 코드 비교로 확인, UI는 미확인.

### [P2] 도구 패널 저장 위치 복구가 창 전체를 화면 안에 보장하지 않음

- 위치: `Sources/Windows.swift:58`, `:62`.
- 재현 조건: 패널 일부만 보이는 위치를 저장하거나 모니터 해상도를 낮춘다. 원점+10 한 점만 화면 안이면 그대로 복구한다.
- 영향: 종료·설정 버튼이 화면 밖으로 나갈 수 있다. 기준 버전 도구 패널 높이는 buildCells 합산 718pt라 낮은 해상도에서는 정상 위치에서도 넘칠 수 있다.
- 상태: Claude 파일이라 미수정. visibleFrame 기준 창 전체 보정 및 높이 초과 시 스크롤/접기 제안·전달. 실제 저해상도 모니터는 미확인.

## UX 제안 — 2단계 분담 대상

- **[P2] 첫 실행 진입 안내** — `Sources/AppController.swift:22`: 최초 실행은 작은 상태 아이콘만 나온다. 현재 단축키, 우클릭 설정, Esc 종료를 보여 주는 첫 실행 안내와 다시 여는 도움말을 제안한다. 미수정. 실제 초보 사용자 관찰은 하지 않았다.
- **[P2] 도구·색 접근성** — `Sources/Windows.swift:82`, `:200`, `Sources/ColorsWindow.swift:40`, `:81`: 도구 셀·색 견본·프리셋 행은 직접 그리는 NSView와 mouseDown이며 버튼별 접근성 액션이 없다. 도구 아이콘 이름도 nil이다. NSButton 또는 접근성 자식 요소, 선택 상태, 키보드 이동, 현재 단축키 툴팁을 제안한다. 미수정. VoiceOver 검증은 미실행.
- **[P2] 저장 결과·권한 오류 안내** — `Sources/CanvasView.swift:822`: 저장 성공은 소리만, 실패는 로그와 비프만 제공한다. 저장 위치 링크/파일 보기와 실패 이유를 표시해야 사용자가 Desktop 접근 거부를 복구할 수 있다. 화면 녹화·손쉬운 사용 권한을 필수로 요청할 근거는 이 구현에 없다. 미수정.
- **[P2] 모니터 분리 시 그림 보존 정책** — `Sources/AppController.swift:83`: 분리된 화면의 OverlayWindow를 배열에서 버리므로 재연결 때 빈 캔버스를 만든다. 연결 해제 시 세션 캐시를 유지할지, 저장 안내를 할지 정할 필요가 있다. 현재 동작은 코드로 확인했고 실기기 탈착은 미확인. 미수정.
- **[P2] 다시 실행 진입점** — `Sources/Windows.swift:164` 인근: 패널에 undo만 있고 redo가 없다. 단축키를 모르면 복원 방법을 찾기 어렵다. undo/redo 활성 상태와 툴팁을 함께 제공하길 제안한다. 미수정.
- **[P2] 배포 준비** — `build.sh:19`: 현재는 ad-hoc 서명과 로컬 컴파일 설치다. 판매용 다운로드를 제공한다면 서명·공증·업데이트 실패 복구와 버전 표시를 별도로 설계해야 한다. 이번 감사에서 배포 인증서나 배포 계정은 조사하지 않았다. 미수정.

## 검증과 남은 한계

직접 실행한 검증:

- 각 코드 커밋 전 `./build.sh` 성공. 마지막 `042076c` 빌드 종료 코드 0, SDK `MacOSX26.5.sdk`. install 인자는 사용하지 않았다.
- `zsh -n build.sh tools/sdk.sh tools/make-icon.sh`, `bash -n install.sh`, `git diff --check` 통과.
- 임시 하네스 `/tmp/screenink-codex-audit/`: Sources에서 앱 main을 제외한 복사본과 별도 main을 swiftc로 컴파일. 복사본의 UserDefaults 참조 및 Settings.shared를 `codex-test-screenink-audit` 도메인으로 바꿨고, 각 실행 시작/끝에 그 테스트 도메인만 정리했다.
- 테스트 실행: `audit settings`, `audit recorder`, `audit hotkey` 통과. 원본 Canvas에 대한 `audit hand-clear`, `audit clear-stroke`는 의도한 실패를 재현했다. 로그는 같은 임시 디렉터리에 있다. 임시 파일은 저장소에 커밋하지 않았다.
- SDK 공백 경로 테스트는 가짜 도구와 파일만 사용했다. 설치 스크립트는 실행하지 않았다.

미확인: 실제 UI 포커스·다중 모니터 탈착·Retina 혼합 배율·전체 화면 Spaces·fn 키 하드웨어 이벤트·태블릿·VoiceOver·Desktop 권한 거부·로그인 승인·설치 실패 주입. 메모리와 CPU는 계측하지 않았다. 타이머는 앱 수명 동안 60Hz로 유지되고, 진행 중 레이저는 mouseUp 전까지 점 배열을 줄이지 않는 것을 확인했지만 장시간 성능 저하를 수치로 재현하지 않아 결함으로 단정하지 않는다.

독립 감사자를 추가로 만들지 않았다(요청의 생성 금지). Claude 수정 diff와 Codex 수정 diff의 상호 검토는 다음 단계에 남아 있다.
