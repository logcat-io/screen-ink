import AppKit
import ServiceManagement
import SwiftUI

/// 메뉴 막대 아이콘 오른쪽 클릭이나 도구 패널의 톱니로 여는 설정 패널.
/// NSMenu는 오버레이(102)보다 낮은 층(101)에 떠서 그리는 중엔 가려지고, 메뉴 추적이 끊기면 안 열리기도 해서
/// 직접 띄우는 패널로 바꿨다. 바깥을 누르거나 Esc를 누르면 닫힌다.
final class SettingsPanel: NSPanel {
    private let model: SettingsModel
    private let hosting: NSHostingView<SettingsView>
    private var monitors: [Any] = []
    /// 연 시각. 여는 클릭이 남긴 이벤트(같은 클릭의 mouseUp, 중복 action)에 바로 닫히지 않게 쓴다.
    private var shownAt: TimeInterval = 0
    var justOpened: Bool { ProcessInfo.processInfo.systemUptime - shownAt < 0.3 }
    /// 닫힌 뒤 그리기 중이면 캔버스에 키 입력을 돌려준다.
    var onHide: (() -> Void)?

    init(controller: AppController) {
        model = SettingsModel(controller: controller)
        hosting = NSHostingView(rootView: SettingsView(model: model))
        let size = hosting.fittingSize
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)

        let effect = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.maskImage = SettingsPanel.roundedMask(radius: 14)
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)
        contentView = effect

        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 2)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// anchor는 화면 좌표. below면 그 아래 가운데(메뉴 막대), 아니면 오른쪽 옆(도구 패널)에 띄운다.
    func show(anchor: CGRect, below: Bool) {
        model.refresh()
        hosting.layoutSubtreeIfNeeded()
        setContentSize(hosting.fittingSize)
        let size = frame.size
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? CGRect(origin: .zero, size: size)

        var origin: CGPoint
        if below {
            origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.minY - size.height - 6)
        } else {
            origin = CGPoint(x: anchor.maxX + 10, y: anchor.maxY - size.height)
            if origin.x + size.width > area.maxX { origin.x = anchor.minX - 10 - size.width }
        }
        origin.x = min(max(origin.x, area.minX + 8), area.maxX - size.width - 8)
        origin.y = min(max(origin.y, area.minY + 8), area.maxY - size.height)
        setFrameOrigin(origin)
        shownAt = ProcessInfo.processInfo.systemUptime
        orderFrontRegardless()
        makeKey()
        installMonitors()
    }

    func hide() {
        guard isVisible else { return }
        orderOut(nil)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        onHide?()
    }

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        // 다른 앱을 누르면 닫는다.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.justOpened else { return }
                self.hide()
            }
        }) {
            monitors.append(global)
        }
        // 우리 앱 안에서는 캔버스를 누르거나 Esc일 때만 닫는다. 색상 패널·도구 패널을 눌러도 열린 채 둔다.
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { [weak self] event in
            let swallow = MainActor.assumeIsolated { () -> Bool in
                guard let self, !self.justOpened else { return false }
                let closes = event.type == .keyDown
                    ? event.keyCode == 53 && event.window === self
                    : event.window is OverlayWindow
                if closes { self.hide() }
                return closes
            }
            return swallow ? nil : event
        }) {
            monitors.append(local)
        }
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    static func seconds(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.minimumIntegerDigits = 1
        return (formatter.string(from: NSNumber(value: value)) ?? "\(value)") + "초"
    }
}

/// 설정·단축키·그리기 상태가 바뀌면 화면을 다시 그리게 하는 연결 고리. 값 자체는 Settings에 있다.
@MainActor
final class SettingsModel: ObservableObject {
    @Published private(set) var revision = 0
    weak var controller: AppController?

    init(controller: AppController) {
        self.controller = controller
        for name in [Settings.didChange, Shortcuts.didChange, AppController.stateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
    }

    @objc private func changed() { revision += 1 }
    func refresh() { revision += 1 }

    var drawing: Bool { controller?.drawing ?? false }
    var loginEnabled: Bool { SMAppService.mainApp.status == .enabled }

    func shortcut(_ action: ShortcutAction) -> String? { Shortcuts.shared.combo(for: action)?.display }
}

// MARK: - 화면

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    private var s: Settings { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 12) {
                    screenCard
                    laserCard
                }
                .frame(width: 270)
                VStack(spacing: 12) {
                    penCard
                    paletteCard
                }
                .frame(width: 290)
            }
            .fixedSize(horizontal: false, vertical: true)
            footer
        }
        .padding(16)
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("ScreenInk").font(.system(size: 15, weight: .semibold))
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.controller?.toggleDrawing()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.drawing ? "stop.fill" : "pencil.tip")
                    Text(model.drawing ? "그리기 끝내기" : "그리기 시작")
                    if let key = model.shortcut(.toggleDrawing) {
                        Text(key).font(.caption).opacity(0.75)
                    }
                }
                .padding(.horizontal, 4)
            }
            .buttonStyle(PillButtonStyle(active: model.drawing))
        }
    }

    private var status: String {
        if model.drawing { return "그리는 중" }
        return s.ghost ? "고스트 모드 · fn 누르고 그리기" : "쉬는 중"
    }

    private var screenCard: some View {
        Card("화면", symbol: "display") {
            ToggleRow(title: "고스트 모드", symbol: "eye.slash", detail: "그림 유지 · 클릭 통과",
                      shortcut: model.shortcut(.toggleGhost), isOn: s.ghost) { model.controller?.toggleGhost() }
            ToggleRow(title: "화이트보드", symbol: "rectangle.inset.filled",
                      shortcut: model.shortcut(.whiteboard), isOn: s.whiteboard) { s.whiteboard.toggle() }
            ToggleRow(title: "손전등", symbol: "flashlight.on.fill", detail: "Shift만 탭해도 켜짐",
                      shortcut: model.shortcut(.flashlight), isOn: s.flashlight) { s.flashlight.toggle() }
            ToggleRow(title: "커서 헤일로", symbol: "circle.dashed", isOn: s.halo) { s.halo.toggle() }
        }
    }

    private var laserCard: some View {
        Card("레이저가 사라지는 시간", symbol: "laser.burst", stretch: true) {
            SliderRow(title: "흐려지기 전 대기", value: s.fadeDelay, range: Settings.fadeDelayRange,
                      format: SettingsPanel.seconds) { s.fadeDelay = ($0 / 0.05).rounded() * 0.05 }
            SliderRow(title: "흐려지는 시간", value: s.fadeDuration, range: Settings.fadeDurationRange,
                      format: SettingsPanel.seconds) { s.fadeDuration = ($0 / 0.05).rounded() * 0.05 }
            HStack {
                Spacer()
                Button("기본값 (\(SettingsPanel.seconds(Settings.defaultFadeDelay)) · \(SettingsPanel.seconds(Settings.defaultFadeDuration)))") {
                    model.controller?.resetFadeTiming()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private var penCard: some View {
        Card("펜", symbol: "pencil.tip") {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.primary.opacity(0.06))
                    Circle().fill(Color(nsColor: s.color)).frame(width: min(s.width, 26), height: min(s.width, 26))
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("굵기")
                        Spacer()
                        Text("\(Int(s.width.rounded()))pt").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(get: { Double(s.width) }, set: { s.width = CGFloat($0.rounded()) }), in: 1...40)
                        .controlSize(.small)
                }
            }
            Text("그리는 중에 − / + 키나 스크롤로도 바꿀 수 있어")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack(spacing: 0) {
                ForEach(0..<Settings.slotCount, id: \.self) { index in
                    Button {
                        s.colorIndex = index
                    } label: {
                        ZStack {
                            if s.colorIndex == index {
                                Circle().strokeBorder(Color.accentColor, lineWidth: 2).frame(width: 30, height: 30)
                            }
                            Image(nsImage: dotImage(s.palette[index], size: 20))
                        }
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("색 \(index + 1) · 숫자 키 \(index + 1)")
                    if index < Settings.slotCount - 1 { Spacer(minLength: 0) }
                }
            }
            HStack {
                Button {
                    ColorEditor.shared.edit(slot: s.colorIndex)
                } label: {
                    Label("색 \(s.colorIndex + 1) 바꾸기", systemImage: "eyedropper")
                }
                Spacer()
                Button("색 설정…") { model.controller?.openColors() }
            }
            .controlSize(.small)
        }
    }

    private var paletteCard: some View {
        Card("팔레트", symbol: "swatchpalette", stretch: true) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(PalettePreset.all.indices, id: \.self) { index in
                    let preset = PalettePreset.all[index]
                    let selected = preset.matches(s.palette)
                    Button {
                        s.apply(preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(preset.name).font(.caption.weight(.medium))
                            Image(nsImage: preset.swatchImage(dot: 10, gap: 3))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(preset.note)
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Divider()
            HStack(spacing: 8) {
                Button { model.controller?.clearAllScreens() } label: { Label("모두 지우기", systemImage: "trash") }
                Button { model.controller?.saveAllScreens() } label: { Label("PNG 저장", systemImage: "square.and.arrow.down") }
                Button { model.controller?.openShortcuts() } label: { Label("단축키…", systemImage: "keyboard") }
                Spacer()
                Toggle("로그인 시 실행", isOn: Binding(get: { model.loginEnabled }, set: { _ in
                    model.controller?.toggleLoginItem()
                    model.refresh()
                }))
                .toggleStyle(.checkbox)
                Button { model.controller?.quit() } label: { Label("종료", systemImage: "power") }
            }
            .controlSize(.small)
        }
    }

    private func dotImage(_ color: NSColor, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            PalettePreset.drawDot(color, in: rect)
            return true
        }
    }
}

private struct Card<Content: View>: View {
    let title: String
    let symbol: String
    /// 옆 열과 바닥을 맞추려고 남는 세로 공간을 채운다.
    var stretch = false
    let content: Content

    init(_ title: String, symbol: String, stretch: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.stretch = stretch
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: stretch ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

private struct ToggleRow: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    var shortcut: String? = nil
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .frame(width: 18)
                .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            if let shortcut { KeyCap(text: shortcut) }
            Toggle("", isOn: Binding(get: { isOn }, set: { _ in action() }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }
}

private struct SliderRow: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value }, set: onChange), in: range)
                .controlSize(.small)
        }
    }
}

private struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)))
            .foregroundStyle(.secondary)
    }
}

/// 창이 키가 아니어도 색이 빠지지 않는 주 버튼. 그리는 중엔 빨강으로 "끝내기"를 표시한다.
private struct PillButtonStyle: ButtonStyle {
    let active: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(active ? Color(nsColor: .systemRed) : Color.accentColor))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
