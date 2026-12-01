# Claude 변경 교차 리뷰와 2차 UX 검증

2026-12-01. 리뷰 대상은 `c826d42`(제스처 취소), `657cf11`(레이저 색·입자 개편), 추가 요청된 `7691433`(툴바·투명도 수정)다. 통합 검사 기준은 `5b10a06`이다. Claude 소유 파일은 고치지 않고 발견 사항을 전달했다.

P0/P1 결함은 이번 범위에서 찾지 못했다. 1차 감사에서 재현한 이동 중 지우기 크래시와 지운 획의 부활은 통합 코드 하네스에서 해결을 확인했다. 새 중심선의 투명도 문제도 `7691433`에서 고쳐졌음을 확인했다. 남은 P2는 취소 후 다시 그리기 요청, 흰색 반짝이 가시성, 최대 효과의 프레임 비용이다.

## 발견 사항

### [P2] 빈 undo/redo 이력에서 현재 획을 취소해도 다시 그리기를 요청하지 않음

- 위치: `Sources/CanvasView.swift:610` (`cancelGesture`), `:617` (`undo`), `:626` (`redo`).
- 조건: 첫 펜 획을 누른 채 그리다가 실행 취소. 화면이 그 획을 이미 그린 상태이며 undoStack은 비어 있다.
- 근거: `cancelGesture`가 current를 nil로 만든 뒤 undo의 빈 스택 guard가 return한다. `needsDisplay = true`까지 도달하지 않는다. 하네스에서 mouseDown/Dragged → `needsDisplay=false`(그리기 완료 상태) → undo 후 `needsDisplay`가 false인 것을 확인했다.
- 영향: 내부에서는 취소한 획이 다음 redraw까지 화면에 남을 수 있다. redoStack이 비었을 때도 같은 경로다. 실제 표시 잔상은 별도 GUI 재현하지 않았다.
- 제안: `cancelGesture`에서 redraw를 요청한다.
- 상태: Claude에 전달, 수정 예정 응답을 받았다. 이 보고서 기준 미수정.

### [P2] 흰색 반짝이는 흰 바탕에서 완전히 보이지 않음

- 위치: `Sources/LaserStyle.swift:376` 인근 `Sprites.glint`.
- 조건: 지금 색을 흰색으로 두고 반짝이를 사용한다. 새 glint는 밝은 중심과 같은 색의 방사형 번짐만 그린다.
- 근거: 흰 배경에 `Sprites.glint(.white)`를 60px 크기, alpha=1로 합성했다. 입자 영역의 배경 대비 최대 RGB 채널 차이가 **0.0**이었다. 같은 입자는 검은 배경에서 보였다. [비교 이미지](screenshots/laser-light-dark.png)의 맨 아래가 이 입자다.
- 영향: 흰 문서·화이트보드 위에서 이 효과를 켜도 보이지 않는다. 별과 눈송이에는 별도 그림자가 있지만 glint에는 없다.
- 제안: 밝은 색에만 옅은 어두운 외곽/그림자를 적용한다.
- 상태: Claude에 전달, 수정 예정 응답을 받았다. 이 보고서 기준 미수정.

### [P2] 강한 글로우·binary 600개에서 60Hz 프레임 예산 초과

- 위치: `Sources/LaserStyle.swift:542` 인근 글로우 6회 pass, `:277` 인근 binary 4글자 draw, `:437` LaserStroke.
- 조건: Apple M5 Pro, `swiftc -O`, 1920×1080 RGBA 비트맵, 캐시를 한 번 데운 뒤 25회 평균. 획은 600점, x 간격 2.5pt, y=540+sin(i/45)×300, 폭 6pt, 프리즘 색, 전체 alpha=1. 가로 폭 약 1500pt이며 곡선 길이는 그보다 길다.
- 결과:

| 경로 | 평균 ms/frame |
|---|---:|
| 위 획, 글로우 끔 | 4.44 |
| 위 획, 글로우 켬 | 19.94 |
| 별 600개 | 5.74 |
| 눈 600개 | 1.24 |
| 반짝이 600개 | 3.17 |
| 코드 600개 | 7.49 |
| binary 600개 | 19.18 |

- 영향: 단일 경로만으로 60Hz의 16.7ms를 넘는다. 실제 앱은 여기에 다른 획과 포인터·창 합성 비용이 더해진다. 이 수치를 실화면 FPS로 해석하면 안 된다. Retina·다중 화면 FPS는 미측정이다.
- 제안: 글로우 pass를 합치거나 낮은 해상도 중간 이미지를 재사용하고, binary 꼬리 4글자를 한 스프라이트로 합쳐 본다. 품질 단계나 입자 상한을 조절할 경우 원래 모양과 함께 비교해야 한다.
- 상태: 측정값과 조건을 Claude에 전달. 미수정.

### [P2, 수정 확인] 완전 투명한 색에도 밝은 중심선이 남음

- 최초 위치: `657cf11`의 `Sources/LaserStyle.swift:115` (`OKLab.lighten`)와 LaserStroke 중심선 pass.
- 근거: `solid`, source alpha=0, glow=false로 미리보기를 렌더링했을 때 최대 출력 alpha가 **0.549**였다. lighten이 source alpha를 버리고 불투명 NSColor를 반환했다.
- 수정: Claude `7691433`에서 source alpha를 보존했다. 병합 후 같은 픽셀 하네스에서 최대 alpha **0.0**을 독립 확인했다.
- 한계: 반투명 획은 여러 pass를 겹쳐 합성하므로 지정 alpha와 최종 alpha가 같지는 않다. Claude는 이를 의도한 합성으로 설명했다.

## 확인 결과와 검증 범위

- **제스처 취소**: `c826d42`의 items.indices 가드와 undo/redo/clearAll의 cancelGesture 호출을 diff로 확인했다. 현재 소스에서 사각형 대신 번호 배지를 잡고 clear→drag를 실행해 크래시가 없음을 확인했다. pen drag→clear→mouseUp 뒤 items가 비어 있는 것도 통과했다. 빈 이력의 redraw 누락은 위 별도 항목이다.
- **Shift와 텍스트**: `657cf11`은 눌린 마우스 버튼·current·erasing·handIndex를 검사해 Shift tap 후보를 정한다. copy/save는 빈 items 검사보다 commitText가 먼저다. 실제 태블릿·키보드 이벤트와 클립보드 쓰기는 수행하지 않았다.
- **MainActor**: Sprites, GlyphCache, LaserPreviewImage와 Particle.draw는 MainActor로 제한된다. LaserStroke에는 가변 전역 캐시가 없고 현재 호출자는 CanvasView와 MainActor 미리보기다. `-strict-concurrency=complete -warn-concurrency` typecheck는 종료 0이며 `SettingsPanel.swift:507`의 Slider Binding에 non-Sendable closure 경고 1건이 있다. 런타임 경합을 재현한 것은 아니므로 새 데이터 레이스로 단정하지 않는다. Swift 6 전환 때 onChange 격리를 정리할 항목이다.
- **캐시 상한**: Sprites는 삽입 전 count>600에서 clear하므로 최대 601개, GlyphCache는 같은 방식으로 최대 801개다. 무한 증가는 아니다. Sprites의 96×96×4 원시 픽셀만 최대 약 21.1MiB이며 객체·그래픽스 부가 메모리는 별도다. 한꺼번에 비우는 전략은 많은 색을 전환할 때 재생성 지연을 만들 수 있지만 그 지연은 따로 측정하지 않았다.
- **긴 획**: 전체 점의 거리·압력을 매 프레임 훑는 O(n) 비용은 남아 있다. 끝 20점만 보이게 한 테스트에서 600점=0.081ms, 60,000점=0.170ms, 600,000점=1.182ms였다. 이 수치는 LaserStroke만 측정했으며 Canvas의 times.map, 드래그 시 배열 추가 비용은 제외했다. 장시간 실제 드래그 메모리는 미측정이다.
- **저장 ID**: 하네스에서 rainbow→rainbow, candy→candy, flame→flame, ink→mono를 확인했다. 이름·색감 변경과 저장 키 호환은 구분된다.
- **SeededRandom**: SplitMix64의 wrapping 연산과 `Particle.make(using:)`의 난수 전달 경로를 읽었다. 미리보기는 seed=7을 사용하고 내부 난수도 같은 생성기를 사용한다. 무작위 시스템 난수 호출로 빠지는 경로는 찾지 못했다.
- **미리보기 배율**: size 280×80, scale=2에서 비트맵 560×160, CGContext CTM 배율 2를 확인했다. 임의로 scaleBy를 한 번 더 적용하면 이중 확대가 된다.
- **배경 가시성**: [밝은/어두운 배경 비교](screenshots/laser-light-dark.png)는 새 그라데이션의 글로우 획을 흰색·검은색 위에 렌더링한 이미지다. 흑백은 반대색 외곽을 유지한다. 샴페인·로즈 골드 등 밝은 색은 흰 배경에서 약해지지만 이 이미지에서 구분 가능했다. 흰 glint는 위 결함으로 분리했다. 다양한 앱의 복잡한 배경은 미확인이다.
- **툴바 `7691433`**: 새 도구·redo·adjustActiveSize 연결, 동적 단축키 툴팁, selected 상태, mouseUp 시 같은 셀에서만 실행하는 경로를 읽었다. 504pt 높이로 줄였고 저장 위치는 visibleFrame 안으로 보정한다. VoiceOver 실제 이동, 매우 낮은 해상도, 표시 중 모니터 탈착은 미확인이다. accessibilityChildren이 조회 때마다 새 요소를 만들므로 VoiceOver 포커스 유지도 실기기로 확인할 필요가 있다. 이를 확인된 결함으로 세지는 않았다.

## Codex UX 구현 검증

구현 커밋 `68cc3b2`, `c303f1b`. `showOnboarding`은 @objc이며 SettingsPanel 도움말 selector로 호출할 수 있다.

- 첫 실행은 `onboardingShown`이 없을 때 한 번 안내한다. 도움말은 언제든 다시 연다. 실제 단축키와 비활성 상태를 표시한다. 시작하기·닫기는 창만 닫는다. demo/start 등 개발용 실행 인자는 자동 안내를 생략한다.
- 헤일로만 켜져 있으면 편집 창을 normal/현재 Space에 둔다. 고스트는 주석·화이트보드가 창을 덮을 수 있어 승격을 유지한다. 공유 색상 패널도 같은 모드 경계로 레벨을 갱신한다.
- 화면 분리 전에 텍스트를 확정하고 items를 displayID로 보관한다. 재연결하면 복원하고, 모두 지우기는 보관본도 지운다. 메모리에만 보존하며 앱 종료·displayID 변경·undo 이력 복원은 범위 밖이다.
- 저장 성공은 그리는 중이면 힌트와 비모달 Finder 보기 안내를 띄우고, 대기 중이면 Finder에서 파일을 선택한다. 여러 화면 중 일부 실패하면 성공 개수와 실패한 화면의 실제 오류를 표시한다. Canvas의 SnapshotError API를 사용한다.
- 색 견본·프리셋 행에 접근성 버튼 역할, 라벨, 선택 상태, press 액션과 툴팁을 추가했다.

격리 하네스는 `/tmp/screenink-codex-phase2/`에 있다. Sources 복사본에서 UserDefaults를 `codex-test-screenink-phase2`로 치환했고 Settings.shared도 그 도메인을 쓴다. AppController의 private 접근과 화면 목록만 테스트 복사본에서 열어 같은 화면의 분리/재연결을 모사했다. 이 테스트는 실제 모니터 탈착을 대체하지 않는다.

`audit state`에서 분리→복원, 분리 중 clear→재연결, halo/ghost 창 레벨, 색 접근성 역할·프리셋 press, onboardingShown 저장, Canvas 두 회귀를 확인했다. 실제 Desktop에 쓰거나 Finder를 활성화하는 저장 동작, 권한 거부·부분 실패 UI, VoiceOver, 로그인/설치는 실행하지 않았다.

실제 띄운 테스트 창의 windowNumber만 `screencapture -l`로 캡처했다. 전체 화면은 찍지 않았다.

- [온보딩 라이트](screenshots/onboarding-light.png)
- [온보딩 다크](screenshots/onboarding-dark.png)
- [저장 안내](screenshots/save-feedback.png)

`./build.sh`와 diff 공백 검사를 통과했다. 실사용 ScreenInk 프로세스·사용자 defaults·Applications 폴더는 변경하지 않았다. 독립 서브에이전트는 만들지 않았다.
