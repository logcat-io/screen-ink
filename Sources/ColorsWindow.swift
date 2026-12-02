import AppKit

/// macOS 색상 패널을 팔레트 한 칸에 연결한다. 스포이드·투명도·색상환을 그대로 쓴다.
/// 모든 색 편집이 이 한 곳을 거치므로 패널이 엉뚱한 칸을 바꾸는 일이 없다.
@MainActor
final class ColorEditor: NSObject {
    static let shared = ColorEditor()
    static let didChangeSlot = Notification.Name("ScreenInkColorEditorSlot")

    private(set) var slot: Int?
    private var overlaysVisible = false

    func updateWindowLevel(overlaysVisible: Bool) {
        self.overlaysVisible = overlaysVisible
        guard NSColorPanel.sharedColorPanelExists else { return }
        let panel = NSColorPanel.shared
        panel.level = overlaysVisible ? NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 3) : .floating
        panel.collectionBehavior = overlaysVisible ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
    }

    func edit(slot: Int) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        self.slot = slot
        panel.showsAlpha = true
        panel.isContinuous = true
        panel.color = Settings.shared.palette[slot]
        panel.title = L("색 \(slot + 1)", "Color \(slot + 1)")
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        // 그리기 중이면 오버레이(메뉴 막대보다 위) 아래로 깔리지 않게 그 위로 올린다.
        updateWindowLevel(overlaysVisible: overlaysVisible)
        panel.orderFrontRegardless()
        Settings.shared.colorIndex = slot
        NotificationCenter.default.post(name: ColorEditor.didChangeSlot, object: nil)
    }

    @objc private func colorChanged(_ sender: NSColorPanel) {
        guard let slot else { return }
        Settings.shared.setColor(sender.color, at: slot)
    }
}

/// 한 칸을 크게 보여 주는 견본. 누르면 그 칸을 색상 패널로 편집한다.
private final class SlotSwatch: NSView {
    let slot: Int

    init(slot: Int) {
        self.slot = slot
        super.init(frame: NSRect(x: 0, y: 0, width: 38, height: 54))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 38).isActive = true
        heightAnchor.constraint(equalToConstant: 54).isActive = true
        toolTip = L("색 \(slot + 1) 바꾸기", "Edit color \(slot + 1)")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ dirtyRect: NSRect) {
        let settings = Settings.shared
        let dot = CGRect(x: 5, y: 21, width: 28, height: 28)
        if settings.colorIndex == slot {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(ovalIn: dot.insetBy(dx: -3.5, dy: -3.5))
            ring.lineWidth = 2.5
            ring.stroke()
        }
        PalettePreset.drawDot(settings.palette[slot], in: dot)
        let label = NSAttributedString(string: "\(slot + 1)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        label.draw(at: CGPoint(x: bounds.midX - label.size().width / 2, y: 2))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { L("색 \(slot + 1) 바꾸기", "Edit color \(slot + 1)") }
    override func accessibilityValue() -> Any? { Settings.shared.palette[slot].hexString }
    override func isAccessibilitySelected() -> Bool { Settings.shared.colorIndex == slot }
    override func accessibilityPerformPress() -> Bool {
        ColorEditor.shared.edit(slot: slot)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        _ = accessibilityPerformPress()
    }
}

/// 추천 팔레트 한 줄. 누르면 8칸을 통째로 바꾼다.
private final class PresetRow: NSView {
    let preset: PalettePreset
    var onPick: ((PalettePreset) -> Void)?
    private var hovering = false { didSet { needsDisplay = true } }

    init(preset: PalettePreset) {
        self.preset = preset
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 46).isActive = true
        toolTip = L("\(preset.name) 팔레트 적용 · \(preset.note)", "Use \(preset.name) · \(preset.note)")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { L("\(preset.name) 팔레트 적용", "Use \(preset.name) palette") }
    override func accessibilityHelp() -> String? { preset.note }
    override func isAccessibilitySelected() -> Bool { preset.matches(Settings.shared.palette) }
    override func accessibilityPerformPress() -> Bool {
        guard let onPick else { return false }
        onPick(preset)
        return true
    }
    override func mouseDown(with event: NSEvent) { _ = accessibilityPerformPress() }

    override func draw(_ dirtyRect: NSRect) {
        let active = preset.matches(Settings.shared.palette)
        if hovering || active {
            (active ? NSColor.controlAccentColor.withAlphaComponent(0.16) : NSColor.labelColor.withAlphaComponent(0.06)).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        }
        let name = NSAttributedString(string: preset.name + (active ? "  ✓" : ""), attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ])
        name.draw(at: CGPoint(x: 10, y: 24))
        let note = NSAttributedString(string: preset.note, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        note.draw(at: CGPoint(x: 10, y: 7))
        let dot: CGFloat = 18
        let gap: CGFloat = 5
        var x = bounds.maxX - 10 - CGFloat(preset.colors.count) * (dot + gap) + gap
        for color in preset.colors {
            PalettePreset.drawDot(color, in: CGRect(x: x, y: (bounds.height - dot) / 2, width: dot, height: dot))
            x += dot + gap
        }
    }
}

private final class FlippedStackContainer: NSView {
    override var isFlipped: Bool { true }
}

final class ColorsWindowController: NSWindowController {
    private var swatches: [SlotSwatch] = []
    private var rows: [PresetRow] = []

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 600),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("ScreenInk 색", "ScreenInk Colors")
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 460, height: 360)
        self.init(window: window)
        build()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.didChange, object: nil)
    }

    private func build() {
        guard let window else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(header(L("지금 팔레트", "Current palette")))
        let hint = NSTextField(wrappingLabelWithString:
            L("칸을 누르면 색상 패널이 열려. 스포이드로 화면 색을 집거나 불투명도를 낮춰 형광펜처럼 쓸 수 있어. 그리는 중에는 도구 패널의 색을 오른쪽 클릭하거나 ⌘I로도 열려.",
              "Click a swatch to open the color panel. Pick a color from the screen with the eyedropper, or lower the opacity to use it like a highlighter. While drawing, right-click a swatch in the tool panel or press ⌘I."))
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: 12)
        hint.preferredMaxLayoutWidth = 410
        stack.addArrangedSubview(hint)

        swatches = (0..<Settings.slotCount).map { SlotSwatch(slot: $0) }
        let slotRow = NSStackView(views: swatches)
        slotRow.orientation = .horizontal
        slotRow.spacing = 12
        stack.addArrangedSubview(slotRow)
        stack.setCustomSpacing(22, after: slotRow)

        stack.addArrangedSubview(header(L("추천 팔레트", "Palettes")))
        for preset in PalettePreset.all {
            let row = PresetRow(preset: preset)
            row.onPick = { Settings.shared.apply($0) }
            rows.append(row)
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        let document = FlippedStackContainer()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        let scroll = NSScrollView(frame: window.contentLayoutRect)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = document
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        window.contentView = scroll
    }

    private func header(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        return label
    }

    @objc private func refresh() {
        swatches.forEach { $0.needsDisplay = true }
        rows.forEach { $0.needsDisplay = true }
        for view in swatches + rows.map({ $0 as NSView }) {
            NSAccessibility.post(element: view, notification: .valueChanged)
        }
    }
}
