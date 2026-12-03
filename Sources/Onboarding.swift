import AppKit
import SwiftUI

/// 첫 실행 안내와 설정의 도움말에서 함께 쓰는 창. 안내를 열어도 그리기를 시작하지 않는다.
final class OnboardingWindowController: NSWindowController {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 540),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("ScreenInk 시작하기", "Welcome to ScreenInk")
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
                    Text(L("화면 위에 바로 그려 봐", "Draw right on your screen")).font(.system(size: 23, weight: .semibold))
                    Text(L("설명하고 싶은 곳에, ScreenInk.", "Point it out with ScreenInk."))
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 16) {
                row("menubar.rectangle", title: L("화면 위쪽 메뉴 막대에서 찾아 줘", "Find it in the menu bar"),
                    detail: L("화살표 획 아이콘을 클릭하면 그리기를 켜고 꺼. Dock에는 나타나지 않아.",
                              "Click the arrow-stroke icon to start or stop drawing. ScreenInk doesn't appear in the Dock."))
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: "pencil.tip").frame(width: 22).foregroundStyle(Color.accentColor)
                    Text(L("그리기 시작 / 끝", "Start / stop drawing")).fontWeight(.medium)
                    Spacer()
                    key(.toggleDrawing)
                }
                HStack(spacing: 12) {
                    Image(systemName: "escape").frame(width: 22).foregroundStyle(.secondary)
                    Text(L("그리기를 끝내려면", "To stop drawing"))
                    Spacer()
                    key(.exit)
                }
                Text(exitNote).font(.system(size: 12)).foregroundStyle(.secondary)
                Divider()
                row("cursorarrow.rays", title: L("모르는 아이콘엔 마우스를 올려 봐", "Hover over any tool to see what it does"),
                    detail: L("도구 패널 아이콘마다 이름과 쓰는 법이 바로 옆에 떠.", "Each icon in the tool panel shows its name and how to use it."))
                Divider()
                row("slider.horizontal.3", title: L("아이콘을 오른쪽 클릭하면 설정", "Right-click the icon for settings"),
                    detail: L("색과 단축키를 바꿀 수 있어. 그리는 중에는 도구 패널의 톱니를 눌러 줘.",
                              "Change colors and shortcuts there. While drawing, use the gear in the tool panel."))
            }
            .font(.system(size: 13))
            .padding(16)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 15) {
                feature("pin", title: L("그림 고정", "Pin drawings"), action: .toggleGhost,
                        detail: L("그림은 화면에 남기고 아래 앱을 그대로 써. ⌃(Control)를 누른 동안은 다시 그릴 수 있어.",
                                  "Keep drawings on screen and keep using the app below. Hold ⌃ (Control) to draw again."))
                feature("cursorarrow.motionlines", title: L("그리면서 아래 앱 쓰기", "Use the app below while drawing"), action: nil,
                        detail: L("그리는 중에도 스크롤은 아래 앱으로 가고, ⌃를 누른 채 누르면 아래 앱이 눌려. 오른쪽 버튼으로 끌면 어떤 도구에서든 지워.",
                                  "Scrolling still reaches the app below, and ⌃-click clicks it. Drag with the right button to erase with any tool."))
                feature("circle.circle", title: L("커서 링", "Cursor ring"), action: .haloAnywhere,
                        detail: L("그리기를 꺼도 커서 둘레에 링이 따라와서 발표 화면에서 커서가 잘 보여.",
                                  "A ring follows the cursor, even when you're not drawing, so viewers can find it."))
            }

            HStack {
                Button(L("닫기", "Close"), action: close).keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("시작하기", "Get started"), action: close)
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
        if model.key(.exit) == "Esc" {
            return L("Esc를 누르면 그리기를 끝내고 원래 앱으로 돌아가.", "Press Esc to stop drawing and go back to your app.")
        }
        return L("기본 종료 키는 Esc야. 지금은 위에 표시된 설정을 따라. 도구 패널의 종료 버튼으로도 나갈 수 있어.",
                 "The default is Esc; your current setting is shown above. The ✕ in the tool panel works too.")
    }

    @ViewBuilder private func key(_ action: ShortcutAction?) -> some View {
        if action == nil {
            EmptyView()
        } else if let action, let text = model.key(action) {
            Text(text).font(.system(size: 12, weight: .medium, design: .rounded))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
                .accessibilityLabel(L("단축키 ", "Shortcut ") + text)
        } else {
            Text(L("단축키 없음", "No shortcut")).font(.system(size: 11)).foregroundStyle(.secondary)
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

    private func feature(_ symbol: String, title: String, action: ShortcutAction?, detail: String) -> some View {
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
