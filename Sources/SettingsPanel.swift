import AppKit
import ServiceManagement
import SwiftUI

/// 메뉴 막대 아이콘 오른쪽 클릭이나 도구 패널의 톱니로 여는 설정 패널.
/// NSMenu는 오버레이(102)보다 낮은 층(101)에 떠서 그리는 중엔 가려지고, 메뉴 추적이 끊기면 안 열리기도 해서
/// 직접 띄우는 패널로 바꿨다. 바깥을 누르거나 Esc를 누르면 닫힌다.
final class SettingsPanel: NSPanel {
    private let model: SettingsModel
    private let hosting: NSHostingView<SettingsView>
    private let scroll = NSScrollView()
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
        // 화면이 패널보다 낮으면(작은 노트북·확대 해상도) 잘리지 않고 스크롤되게 스크롤 뷰에 담는다.
        scroll.frame = effect.bounds
        scroll.autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        hosting.frame = CGRect(origin: .zero, size: size)
        scroll.documentView = hosting
        effect.addSubview(scroll)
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
        let content = hosting.fittingSize
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? CGRect(origin: .zero, size: content)
        hosting.setFrameSize(content)
        setContentSize(CGSize(width: content.width, height: min(content.height, area.height - 16)))
        scroll.documentView?.scroll(.zero)
        let size = frame.size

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
        return (formatter.string(from: NSNumber(value: value)) ?? "\(value)") + L("초", "s")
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
            screenChips
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 12) {
                    laserLookCard
                }
                .frame(width: 290)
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
                // AppController.showOnboarding은 Codex 쪽 첫 실행 안내에서 붙는다. 선택자로 불러 둘 사이 빌드 순서를 끊는다.
                NSApp.sendAction(Selector(("showOnboarding")), to: model.controller, from: nil)
            } label: {
                Image(systemName: "questionmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L("처음 쓰는 법 다시 보기", "Show the quick tour again"))
            Button {
                model.controller?.toggleDrawing()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.drawing ? "stop.fill" : "pencil.tip")
                    Text(model.drawing ? L("그리기 끝내기", "Stop drawing") : L("그리기 시작", "Start drawing"))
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
        if model.drawing { return L("그리는 중", "Drawing") }
        return s.ghost ? L("그림 고정 · ⌃ 누르고 그리기", "Pinned · hold ⌃ to draw") : L("쉬는 중", "Idle")
    }

    /// 화면 토글 네 개. 아이콘·이름·단축키를 세로로 쌓은 타일이라 이름이 길어도 줄이 바뀌지 않는다.
    private var screenChips: some View {
        HStack(spacing: 8) {
            ModeTile(title: L("그림 고정", "Pin"), symbol: s.ghost ? "pin.fill" : "pin", shortcut: model.shortcut(.toggleGhost), isOn: s.ghost,
                     help: L("그리기를 끝내도 그림을 화면에 남긴다. 클릭은 아래 앱으로 가고, ⌃(Control)를 누른 동안만 그린다",
                             "Keep drawings on screen after you stop drawing. Clicks go to the app below; hold ⌃ (Control) to draw")) {
                model.controller?.toggleGhost()
            }
            ModeTile(title: L("화이트보드", "Whiteboard"), symbol: "rectangle.inset.filled", shortcut: model.shortcut(.whiteboard), isOn: s.whiteboard,
                     help: L("흰 바탕을 깔고 그 위에 그린다", "Draw on a white sheet")) { s.whiteboard.toggle() }
            ModeTile(title: L("스포트라이트", "Spotlight"), symbol: "flashlight.on.fill", shortcut: model.shortcut(.flashlight), isOn: s.flashlight,
                     help: L("그리는 동안 커서 주변만 밝게 비춘다", "Dim everything but the area around the cursor while drawing")) { s.flashlight.toggle() }
            ModeTile(title: L("커서 링", "Cursor ring"), symbol: "circle.circle", shortcut: model.shortcut(.haloAnywhere), isOn: s.halo,
                     help: L("커서 둘레에 링을 띄운다. 그리기가 꺼져 있어도 보인다", "Show a ring around the cursor, even when not drawing")) { s.halo.toggle() }
        }
    }

    private var laserLookCard: some View {
        Card(L("레이저 꾸미기", "Laser style"), symbol: "wand.and.stars", stretch: true) {
            LaserPreview(gradient: LaserGradient.find(s.laserGradient), solid: s.color, width: s.width(for: .laser),
                         opacity: s.laserOpacity, glow: s.laserGlow, effect: s.laserEffect)
                .frame(height: 44)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 8) {
                ForEach(LaserGradient.all, id: \.id) { gradient in
                    let selected = s.laserGradient == gradient.id
                    Button {
                        s.laserGradient = gradient.id
                    } label: {
                        VStack(spacing: 4) {
                            Capsule()
                                .fill(fill(for: gradient))
                                .frame(height: 14)
                                .overlay(edgeBorder(for: gradient))
                                .padding(3)
                                .overlay(Capsule().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                            Text(gradient.name)
                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.primary : Color.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            ToggleRow(title: L("네온 글로우", "Neon glow"), symbol: "sun.max", detail: L("어두운 화면에서 빛나 보이게", "Glows on dark screens"),
                      isOn: s.laserGlow) { s.laserGlow.toggle() }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").frame(width: 18).foregroundStyle(Color.secondary)
                    Text(L("효과", "Effect"))
                    Text(L("긋는 동안 획에서 떨어진다", "Falls from the stroke as you draw")).font(.caption).foregroundStyle(.secondary)
                }
                Picker("", selection: Binding(get: { s.laserEffect }, set: { s.laserEffect = $0 })) {
                    ForEach(LaserEffect.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }
            Divider()
            laserDetailRows
        }
    }

    @ViewBuilder
    private func edgeBorder(for gradient: LaserGradient) -> some View {
        if gradient.invertedEdge {
            Capsule().strokeBorder(LinearGradient(colors: gradient.edgeColors.map { Color(nsColor: $0) },
                                                  startPoint: .leading, endPoint: .trailing), lineWidth: 2.5)
        } else {
            Capsule().strokeBorder(Color.primary.opacity(0.15))
        }
    }

    private func fill(for gradient: LaserGradient) -> AnyShapeStyle {
        if gradient.isSolid { return AnyShapeStyle(Color(nsColor: s.color)) }
        return AnyShapeStyle(LinearGradient(colors: gradient.previewColors().map { Color(nsColor: $0) },
                                            startPoint: .leading, endPoint: .trailing))
    }

    private var laserDetailRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            SliderRow(title: L("투명도", "Transparency"), value: 1 - s.laserOpacity, range: 0...0.8,
                      format: { "\(Int(($0 * 100).rounded()))%" }) { s.laserOpacity = 1 - ($0 * 20).rounded() / 20 }
            SliderRow(title: L("흐려지기 전 대기", "Delay before fading"), value: s.fadeDelay, range: Settings.fadeDelayRange,
                      format: SettingsPanel.seconds) { s.fadeDelay = ($0 / 0.05).rounded() * 0.05 }
            SliderRow(title: L("흐려지는 시간", "Fade duration"), value: s.fadeDuration, range: Settings.fadeDurationRange,
                      format: SettingsPanel.seconds) { s.fadeDuration = ($0 / 0.05).rounded() * 0.05 }
            HStack {
                Spacer()
                Button(L("기본값", "Default") + " (\(SettingsPanel.seconds(Settings.defaultFadeDelay)) · \(SettingsPanel.seconds(Settings.defaultFadeDuration)))") {
                    model.controller?.resetFadeTiming()
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private var penCard: some View {
        Card(L("펜·도형", "Pen & shapes"), symbol: "pencil.tip") {
            VStack(spacing: 6) {
                ForEach(WidthGroup.allCases, id: \.self) { group in
                    WidthRow(group: group, value: s.width(for: group), color: s.color,
                             active: s.tool.widthGroup == group) { s.setWidth($0, for: group) }
                }
            }
            .help(L("도구마다 굵기를 따로 기억한다. 그리는 중엔 − / + 키나 ⌥+스크롤로 지금 도구의 굵기만 바뀐다. 그냥 스크롤은 아래 앱으로 간다",
                    "Each tool keeps its own size. While drawing, − / + or ⌥+scroll changes only the current tool. Plain scrolling goes to the app below"))
            HStack(spacing: 8) {
                Text(L("도형 채우기", "Shape fill"))
                Spacer(minLength: 4)
                Picker("", selection: Binding(get: { s.shapeFill }, set: { s.shapeFill = $0 })) {
                    ForEach(ShapeFill.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 168)
            }
            .help(L("사각형·원 속을 채운다. 그리는 중엔 \(model.shortcut(.shapeFill) ?? "단축키")로 바꾼다",
                    "Fills rectangles and circles. While drawing, press \(model.shortcut(.shapeFill) ?? "its shortcut") to switch"))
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
                    .help(L("색 \(index + 1) · 숫자 키 \(index + 1)", "Color \(index + 1) · key \(index + 1)"))
                    if index < Settings.slotCount - 1 { Spacer(minLength: 0) }
                }
            }
            HStack(spacing: 8) {
                Button {
                    ColorEditor.shared.edit(slot: s.colorIndex)
                } label: {
                    Label(L("색 \(s.colorIndex + 1) 바꾸기", "Edit color \(s.colorIndex + 1)"), systemImage: "eyedropper")
                }
                Spacer(minLength: 8)
                Button { model.controller?.openColors() } label: { Label(L("색 설정", "Colors…"), systemImage: "slider.horizontal.3") }
            }
            .buttonStyle(PanelButtonStyle())
        }
    }

    private var paletteCard: some View {
        Card(L("팔레트", "Palettes"), symbol: "swatchpalette", stretch: true) {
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
        VStack(spacing: 12) {
            Divider()
            HStack(spacing: 8) {
                Button { model.controller?.clearAllScreens() } label: { Label(L("모두 지우기", "Clear all"), systemImage: "trash") }
                Button { model.controller?.saveAllScreens() } label: { Label(L("PNG로 저장", "Save PNG"), systemImage: "square.and.arrow.down") }
                Button { model.controller?.openShortcuts() } label: { Label(L("단축키", "Shortcuts"), systemImage: "keyboard") }
                Spacer(minLength: 8)
                Toggle(L("로그인 시 실행", "Open at login"), isOn: Binding(get: { model.loginEnabled }, set: { _ in
                    model.controller?.toggleLoginItem()
                    model.refresh()
                }))
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
                .fixedSize()
                Button { model.controller?.quit() } label: { Label(L("종료", "Quit"), systemImage: "power") }
            }
            .buttonStyle(PanelButtonStyle())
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
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Capsule().fill(active ? Color(nsColor: .systemRed) : Color.accentColor))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// 설정 패널의 보조 단추: 높이 28, 둥근 모서리, 옅은 바탕. 창이 키가 아니어도 색이 빠지지 않는다.
private struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(PanelLabelStyle())
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct PanelLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            configuration.title
        }
    }
}

/// 도구 묶음 하나의 굵기 줄: 아이콘, 이름, 슬라이더, 값. 지금 쓰는 도구 묶음은 강조색으로 표시한다.
private struct WidthRow: View {
    let group: WidthGroup
    let value: CGFloat
    let color: NSColor
    let active: Bool
    let onChange: (CGFloat) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: group.symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
                .frame(width: 16)
            Text(group.title)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .frame(width: L10n.isKorean ? 56 : 76, alignment: .leading)
            Slider(value: Binding(get: { Double(value) }, set: { onChange(CGFloat($0.rounded())) }),
                   in: Double(group.range.lowerBound)...Double(group.range.upperBound))
                .controlSize(.mini)
            Text(label)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(active ? Color.accentColor.opacity(0.12) : Color.clear))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(group.title + L(" 굵기", " size"))
        .accessibilityValue(label)
    }

    /// 글자는 굵기 대신 실제 글자 크기로 보여 준다.
    private var label: String {
        let shown = group == .text ? CanvasView.fontSize(for: value) : value
        return "\(Int(shown.rounded()))pt"
    }
}

/// 화면 모드 타일: 위에 아이콘, 가운데 이름, 아래 단축키. 켜지면 강조색으로 채운다.
private struct ModeTile: View {
    let title: String
    let symbol: String
    let shortcut: String?
    let isOn: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .frame(height: 20)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(shortcut ?? L("단축키 없음", "No shortcut"))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .opacity(isOn ? 0.85 : 0.5)
            }
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isOn ? Color.accentColor : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isOn ? Color.white.opacity(0.15) : Color.primary.opacity(0.09)))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? L("켬", "On") : L("끔", "Off"))
    }
}

/// 레이저 꾸미기 미리보기: 어두운 칸에 실제 레이저와 같은 코드로 그린 물결 한 줄.
private struct LaserPreview: View {
    let gradient: LaserGradient
    let solid: NSColor
    let width: CGFloat
    let opacity: Double
    let glow: Bool
    let effect: LaserEffect

    var body: some View {
        GeometryReader { proxy in
            Image(nsImage: LaserPreviewImage.make(
                size: proxy.size,
                look: LaserLook(gradient: gradient, opacity: CGFloat(opacity), glow: glow),
                color: solid, width: width, effect: effect))
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
