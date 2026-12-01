import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

/// 화면 하나를 통째로 덮는 투명 창. 메뉴 막대·Dock 위에 뜨고 모든 데스크톱에 따라다닌다.
final class OverlayWindow: NSPanel {
    static let overlayLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))

    let canvas: CanvasView
    let displayID: CGDirectDisplayID

    init(screen: NSScreen) {
        displayID = screen.displayID
        canvas = CanvasView(frame: CGRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = OverlayWindow.overlayLevel
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        contentView = canvas
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// 도구 팔레트. 클릭해도 키 창을 빼앗지 않아서 캔버스가 계속 단축키를 받는다.
final class ToolPanel: NSPanel {
    init(controller: AppController) {
        let view = ToolPanelView(controller: controller)
        let size = view.frame.size
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // 어두운 반투명 재질 위에 도구를 얹는다. 모서리는 마스크로 둥글게.
        let material = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.appearance = NSAppearance(named: .darkAqua)
        material.maskImage = ToolPanel.mask(radius: 14)
        view.frame = material.bounds
        material.addSubview(view)
        contentView = material
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 1)
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        NotificationCenter.default.addObserver(self, selector: #selector(didMove), name: NSWindow.didMoveNotification, object: self)
    }

    private static func mask(radius: CGFloat) -> NSImage {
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

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(near screen: NSScreen?) {
        guard !isVisible else { return }
        if let saved = UserDefaults.standard.string(forKey: "panelOrigin") {
            let wanted = CGRect(origin: NSPointFromString(saved), size: frame.size)
            // 저장한 자리가 걸친 화면 안으로 창 전체를 끌어들인다. 해상도가 바뀌어도 버튼이 화면 밖에 남지 않는다.
            if let target = NSScreen.screens.first(where: { $0.visibleFrame.intersects(wanted) }) {
                setFrameOrigin(ToolPanel.fit(wanted, in: target.visibleFrame).origin)
                orderFrontRegardless()
                return
            }
        }
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        setFrameOrigin(ToolPanel.fit(CGRect(x: visible.minX + 16, y: visible.midY - frame.height / 2,
                                            width: frame.width, height: frame.height), in: visible).origin)
        orderFrontRegardless()
    }

    static func fit(_ rect: CGRect, in area: CGRect) -> CGRect {
        var r = rect
        r.origin.x = min(max(r.minX, area.minX), area.maxX - r.width)
        r.origin.y = min(max(r.minY, area.minY), area.maxY - r.height)
        return r
    }

    @objc private func didMove() {
        UserDefaults.standard.set(NSStringFromPoint(frame.origin), forKey: "panelOrigin")
    }
}

/// 도구 패널 안의 단추 하나. 손으로 그리는 뷰라 손쉬운 사용(VoiceOver)에 단추로 알려 준다.
private final class ToolCellElement: NSAccessibilityElement {
    var press: () -> Void = {}
    override func accessibilityPerformPress() -> Bool { press(); return true }
}

final class ToolPanelView: NSView, NSViewToolTipOwner {
    private struct Cell {
        let rect: CGRect
        let label: String
        /// 툴팁에 함께 보여 줄 단축키.
        var shortcut: ShortcutAction? = nil
        var isSelected: () -> Bool = { false }
        let draw: (CGRect) -> Void
        let action: () -> Void
        /// 오른쪽 클릭(또는 ⌃클릭) 동작.
        var secondary: (() -> Void)? = nil
    }

    private static let panelWidth: CGFloat = 88
    private static let margin: CGFloat = 8
    private weak var controller: AppController?
    private var cells: [Cell] = []
    /// 묶음 사이 구분선의 y.
    private var dividers: [CGFloat] = []
    private var hovered: Int?
    private var pressed: Int?

    init(controller: AppController) {
        self.controller = controller
        super.init(frame: .zero)
        let height = buildCells()
        setFrameSize(CGSize(width: ToolPanelView.panelWidth, height: height))
        for (i, cell) in cells.enumerated() { addToolTip(cell.rect, owner: self, userData: UnsafeMutableRawPointer(bitPattern: i + 1)) }
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.didChange, object: nil)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("ScreenInk 도구")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func refresh() { needsDisplay = true }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: 칸 배치

    private func buildCells() -> CGFloat {
        let s = Settings.shared
        let m = ToolPanelView.margin
        let inner = ToolPanelView.panelWidth - m * 2
        var y: CGFloat = 20

        func divider() {
            dividers.append(y + 5)
            y += 10
        }
        /// 한 줄을 columns칸으로 나눠 채운다.
        func row(_ height: CGFloat, _ items: [Cell?]) {
            let w = inner / CGFloat(items.count)
            for (i, item) in items.enumerated() {
                guard let item else { continue }
                var cell = item
                cell = Cell(rect: CGRect(x: m + CGFloat(i) * w, y: y, width: w, height: height), label: cell.label,
                            shortcut: cell.shortcut, isSelected: cell.isSelected, draw: cell.draw, action: cell.action,
                            secondary: cell.secondary)
                cells.append(cell)
            }
            y += height
        }
        func button(_ symbol: @escaping () -> String, _ label: String, _ shortcut: ShortcutAction? = nil, size: CGFloat = 15,
                    selected: @escaping () -> Bool = { false }, action: @escaping () -> Void) -> Cell {
            Cell(rect: .zero, label: label, shortcut: shortcut, isSelected: selected,
                 draw: { [unowned self] r in self.symbol(symbol(), in: r, size: size) }, action: action)
        }

        // 도구: 두 칸씩
        var tools: [Cell] = Tool.allCases.map { tool in
            let action = ShortcutAction(rawValue: tool.rawValue)
            return button({ tool.symbol }, action?.title ?? tool.rawValue, action, selected: { s.tool == tool }) { s.tool = tool }
        }
        tools.append(button({ "flashlight.on.fill" }, "손전등", .flashlight, selected: { s.flashlight }) { s.flashlight.toggle() })
        tools.append(button({ "rectangle.inset.filled" }, "화이트보드", .whiteboard, selected: { s.whiteboard }) { s.whiteboard.toggle() })
        stride(from: 0, to: tools.count, by: 2).forEach { i in row(36, [tools[i], i + 1 < tools.count ? tools[i + 1] : nil]) }
        divider()

        // 색: 네 칸씩 두 줄
        let swatches: [Cell] = (0..<Settings.slotCount).map { index in
            Cell(rect: .zero, label: "색 \(index + 1)", shortcut: ShortcutAction(rawValue: "color\(index + 1)"),
                 isSelected: { s.colorIndex == index },
                 draw: { [unowned self] r in self.swatch(index, in: r) },
                 action: { s.colorIndex = index },
                 secondary: { ColorEditor.shared.edit(slot: index) })
        }
        row(24, Array(swatches[0..<4]))
        row(24, Array(swatches[4..<8]))
        y += 4
        row(30, [
            button({ "eyedropper" }, "지금 색 바꾸기 (오른쪽 클릭: 칸마다)", .pickColor, size: 13) { ColorEditor.shared.edit(slot: s.colorIndex) },
            button({ s.shapeFill.symbol }, "도형 채우기", .shapeFill, size: 13) {
                let all = ShapeFill.allCases
                s.shapeFill = all[((all.firstIndex(of: s.shapeFill) ?? 0) + 1) % all.count]
            },
        ])
        divider()

        // 굵기: − 미리보기 +
        row(30, [
            button({ "minus" }, "가늘게", .widthDown, size: 11) { [weak self] in self?.controller?.adjustActiveSize(-1) },
            Cell(rect: .zero, label: "지금 굵기", draw: { [unowned self] r in self.sizePreview(in: r) }, action: {}),
            button({ "plus" }, "굵게", .widthUp, size: 11) { [weak self] in self?.controller?.adjustActiveSize(1) },
        ])
        divider()

        row(36, [
            button({ "arrow.uturn.backward" }, "실행 취소", .undo) { [weak self] in self?.controller?.undoActive() },
            button({ "arrow.uturn.forward" }, "다시 실행", .redo) { [weak self] in self?.controller?.redoActive() },
        ])
        divider()
        row(36, [
            button({ "trash" }, "이 화면 지우기", .clear, size: 14) { [weak self] in self?.controller?.clearActive() },
            button({ "gearshape" }, "설정", .settings, size: 14) { [weak self] in self?.controller?.toggleSettingsFromPanel() },
            button({ "xmark" }, "그리기 끝내기", .exit, size: 13) { [weak self] in self?.controller?.exitDrawing() },
        ])
        return y + m
    }

    // MARK: 그리기

    override func draw(_ dirtyRect: NSRect) {
        // 재질 위에 옅은 테두리와 위쪽 하이라이트를 둘러 유리판처럼 보이게 한다.
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        NSColor(white: 0, alpha: 0.18).setFill()
        outline.fill()
        NSColor(white: 1, alpha: 0.14).setStroke()
        outline.lineWidth = 1
        outline.stroke()

        NSColor(white: 1, alpha: 0.3).setFill()
        NSBezierPath(roundedRect: CGRect(x: bounds.midX - 12, y: 8, width: 24, height: 4), xRadius: 2, yRadius: 2).fill()

        NSColor(white: 1, alpha: 0.1).setFill()
        for y in dividers { CGRect(x: 14, y: y - 0.5, width: bounds.width - 28, height: 1).fill() }

        for (i, cell) in cells.enumerated() {
            let base = cell.rect.insetBy(dx: 2, dy: 2)
            let shape = NSBezierPath(roundedRect: base, xRadius: 8, yRadius: 8)
            if cell.isSelected(), !isSwatch(cell) {
                NSColor.controlAccentColor.setFill()
                shape.fill()
                NSColor(white: 1, alpha: 0.18).setStroke()
                shape.lineWidth = 1
                shape.stroke()
            } else if pressed == i {
                NSColor(white: 1, alpha: 0.2).setFill()
                shape.fill()
            } else if hovered == i {
                NSColor(white: 1, alpha: 0.1).setFill()
                shape.fill()
            }
            cell.draw(cell.rect)
        }
    }

    private func isSwatch(_ cell: Cell) -> Bool { cell.secondary != nil }

    private func symbol(_ name: String, in r: CGRect, size: CGFloat) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 1, alpha: 0.92)]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let s = image.size
        image.draw(in: CGRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func swatch(_ index: Int, in r: CGRect) {
        let d: CGFloat = 13
        let dot = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
        PalettePreset.drawDot(Settings.shared.palette[index], in: dot)
        if Settings.shared.colorIndex == index {
            NSColor.white.setStroke()
            let ring = NSBezierPath(ovalIn: dot.insetBy(dx: -2.5, dy: -2.5))
            ring.lineWidth = 1.5
            ring.stroke()
        }
    }

    /// 지금 도구의 크기: 펜은 굵기 점, 지우개·손전등은 테두리 원.
    private func sizePreview(in r: CGRect) {
        let s = Settings.shared
        let ring: Bool
        let d: CGFloat
        if s.flashlight {
            ring = true; d = 6 + (s.flashlightRadius - 30) / 770 * 16
        } else if s.tool == .eraser {
            ring = true; d = 6 + (s.eraserRadius - 4) / 146 * 16
        } else if s.tool == .highlighter {
            let w = min(Item.highlightWidth(s.width), 90) / 90 * 20 + 2
            Item.highlightColor(s.color).setFill()
            NSBezierPath(roundedRect: CGRect(x: r.midX - 9, y: r.midY - w / 2, width: 18, height: w), xRadius: 1.5, yRadius: 1.5).fill()
            return
        } else {
            ring = false; d = max(2, min(s.width, 22))
        }
        let rect = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
        if ring {
            NSColor(white: 1, alpha: 0.85).setStroke()
            let path = NSBezierPath(ovalIn: rect)
            path.lineWidth = 1.5
            path.stroke()
        } else {
            s.color.setFill()
            NSBezierPath(ovalIn: rect).fill()
        }
    }

    // MARK: 툴팁·손쉬운 사용

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        guard let data, cells.indices.contains(Int(bitPattern: data) - 1) else { return "" }
        let cell = cells[Int(bitPattern: data) - 1]
        guard let action = cell.shortcut, let combo = Shortcuts.shared.combo(for: action) else { return cell.label }
        return "\(cell.label)  \(combo.display)"
    }

    override func accessibilityChildren() -> [Any]? {
        cells.enumerated().compactMap { i, cell in
            guard cell.label != "지금 굵기" else { return nil }
            let element = ToolCellElement()
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(cell.label)
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(cell.rect)
            if cell.isSelected() { element.setAccessibilityValue("선택됨") }
            element.press = { [weak self] in
                cell.action()
                self?.needsDisplay = true
            }
            return element
        }
    }

    // MARK: 마우스

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func index(at event: NSEvent) -> Int? {
        let p = convert(event.locationInWindow, from: nil)
        return cells.firstIndex { $0.rect.contains(p) }
    }

    override func mouseMoved(with event: NSEvent) {
        let i = index(at: event)
        if i != hovered { hovered = i; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        if let i = index(at: event), cells[i].label != "지금 굵기" {
            pressed = i
            needsDisplay = true
        } else {
            window?.performDrag(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; needsDisplay = true }
        guard let i = pressed, index(at: event) == i else { return }
        cells[i].action()
    }

    /// 색 칸은 그 칸 색 바꾸기, 나머지 자리는 설정 패널.
    override func rightMouseDown(with event: NSEvent) {
        if let i = index(at: event), let secondary = cells[i].secondary {
            secondary()
        } else {
            controller?.toggleSettingsFromPanel()
        }
    }
}
