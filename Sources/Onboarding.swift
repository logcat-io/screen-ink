import AppKit
import SwiftUI

/// 첫 실행 안내와 설정의 도움말에서 함께 쓰는 창. 안내를 열어도 그리기를 시작하지 않는다.
final class OnboardingWindowController: NSWindowController {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 540),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "ScreenInk 시작하기"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        let view = OnboardingView(model: OnboardingModel()) { [weak self] in self?.close() }
        let hosting = NSHostingView(rootView: view)
        window.contentView = hosting
        window.setContentSize(hosting.fittingSize)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        defaults.set(true, forKey: "onboardingShown")
    }
}

@MainActor
private final class OnboardingModel: ObservableObject {
    @Published private(set) var revision = 0

    init() {
        NotificationCenter.default.addObserver(self, selector: #selector(changed), name: Shortcuts.didChange, object: nil)
    }

    @objc private func changed() { revision += 1 }
    func key(_ action: ShortcutAction) -> String? { Shortcuts.shared.combo(for: action)?.display }
}

private struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .center, spacing: 14) {
                Image(nsImage: LogoMark.statusImage(active: false, ghost: false))
                    .resizable().scaledToFit().frame(width: 30, height: 30)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 56, height: 56)
                    .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("화면 위에 바로 그려 봐").font(.system(size: 23, weight: .semibold))
                    Text("설명하고 싶은 곳에, ScreenInk.")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 16) {
                row("menubar.rectangle", title: "화면 위쪽 메뉴 막대에서 찾아 줘",
                    detail: "붓 획 아이콘을 왼쪽 클릭하면 그리기를 켜고 꺼. Dock에는 나타나지 않아.")
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: "pencil.tip").frame(width: 22).foregroundStyle(Color.accentColor)
                    Text("그리기 시작 / 끝").fontWeight(.medium)
                    Spacer()
                    key(.toggleDrawing)
                }
                HStack(spacing: 12) {
                    Image(systemName: "escape").frame(width: 22).foregroundStyle(.secondary)
                    Text("그리기를 끝내려면")
                    Spacer()
                    key(.exit)
                }
                Text(exitNote).font(.system(size: 12)).foregroundStyle(.secondary)
                Divider()
                row("slider.horizontal.3", title: "아이콘을 오른쪽 클릭하면 설정",
                    detail: "색과 단축키를 바꿀 수 있어. 그리는 중에는 도구 패널의 톱니를 눌러 줘.")
            }
            .font(.system(size: 13))
            .padding(16)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 15) {
                feature("eye.slash", title: "그림을 남기는 고스트 모드", action: .toggleGhost,
                        detail: "그림은 남기고 아래 앱을 조작해. fn이나 ⌃(Control)를 누른 동안은 다시 그릴 수 있어.")
                feature("circle.dashed", title: "커서를 보여 주는 헤일로", action: .haloAnywhere,
                        detail: "그리기를 꺼도 커서에 노란 원이 따라와.")
            }

            HStack {
                Button("닫기", action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button("시작하기", action: close)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var exitNote: String {
        if model.key(.exit) == "Esc" { return "Esc를 누르면 그리기를 끝내고 원래 앱으로 돌아가." }
        return "기본 종료 키는 Esc야. 지금은 위에 표시된 설정을 따라. 도구 패널의 종료 버튼으로도 나갈 수 있어."
    }

    @ViewBuilder private func key(_ action: ShortcutAction) -> some View {
        if let text = model.key(action) {
            Text(text).font(.system(size: 12, weight: .medium, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                .accessibilityLabel("단축키 \(text)")
        } else {
            Text("단축키 없음").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func row(_ symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(Color.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func feature(_ symbol: String, title: String, action: ShortcutAction, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 22)
                .foregroundStyle(.secondary).padding(.top, 3).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 8)
                    key(action)
                }
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
