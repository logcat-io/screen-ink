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
        super.init(contentRect: CGRect(origin: .zero, size: view.frame.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = view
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

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(near screen: NSScreen?) {
        guard !isVisible else { return }
        if let saved = UserDefaults.standard.string(forKey: "panelOrigin") {
            let origin = NSPointFromString(saved)
            let probe = CGPoint(x: origin.x + 10, y: origin.y + 10)
            if NSScreen.screens.contains(where: { NSMouseInRect(probe, $0.frame, false) }) {
                setFrameOrigin(origin)
                orderFrontRegardless()
                return
            }
        }
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        setFrameOrigin(CGPoint(x: visible.minX + 16, y: visible.midY - frame.height / 2))
        orderFrontRegardless()
    }

    @objc private func didMove() {
        UserDefaults.standard.set(NSStringFromPoint(frame.origin), forKey: "panelOrigin")
    }
}

final class ToolPanelView: NSView {
    private struct Cell {
        let rect: CGRect
        let draw: (CGRect) -> Void
        let action: () -> Void
        /// 오른쪽 클릭(또는 ⌃클릭) 동작.
        var secondary: (() -> Void)? = nil
    }

    private static let panelWidth: CGFloat = 52
    private weak var controller: AppController?
    private var cells: [Cell] = []
    /// 묶음 사이 구분선의 y.
    private var dividers: [CGFloat] = []

    init(controller: AppController) {
        self.controller = controller
        super.init(frame: .zero)
        let height = buildCells()
        setFrameSize(CGSize(width: ToolPanelView.panelWidth, height: height))
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.didChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func refresh() { needsDisplay = true }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func buildCells() -> CGFloat {
        let s = Settings.shared
        let inner = ToolPanelView.panelWidth - 12
        var y: CGFloat = 18

        func divider() {
            dividers.append(y + 6)
            y += 12
        }

        func add(_ height: CGFloat, draw: @escaping (CGRect) -> Void, action: @escaping () -> Void) {
            cells.append(Cell(rect: CGRect(x: 6, y: y, width: inner, height: height), draw: draw, action: action))
            y += height
        }

        for tool in Tool.allCases {
            add(32, draw: { [unowned self] r in self.symbol(tool.symbol, in: r, selected: s.tool == tool) },
                action: { s.tool = tool })
        }
        add(32, draw: { [unowned self] r in self.symbol("flashlight.on.fill", in: r, selected: s.flashlight) },
            action: { s.flashlight.toggle() })
        divider()

        let half = inner / 2
        for row in 0..<((Settings.slotCount + 1) / 2) {
            for col in 0..<2 {
                let index = row * 2 + col
                guard index < Settings.slotCount else { continue }
                let rect = CGRect(x: 6 + CGFloat(col) * half, y: y, width: half, height: 22)
                cells.append(Cell(rect: rect, draw: { [unowned self] r in self.swatch(index, in: r) },
                                  action: { s.colorIndex = index },
                                  secondary: { ColorEditor.shared.edit(slot: index) }))
            }
            y += 22
        }
        add(28, draw: { [unowned self] r in self.symbol("paintpalette", in: r, selected: false, size: 14) },
            action: { ColorEditor.shared.edit(slot: s.colorIndex) })
        divider()

        add(28, draw: { r in
            let d = min(s.width, 24)
            s.color.setFill()
            NSBezierPath(ovalIn: CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)).fill()
        }, action: {})
        cells.append(Cell(rect: CGRect(x: 6, y: y, width: half, height: 22),
                          draw: { [unowned self] r in self.symbol("minus", in: r, selected: false, size: 10) },
                          action: { s.width = (s.width - 1).clamped(1, 40) }))
        cells.append(Cell(rect: CGRect(x: 6 + half, y: y, width: half, height: 22),
                          draw: { [unowned self] r in self.symbol("plus", in: r, selected: false, size: 10) },
                          action: { s.width = (s.width + 1).clamped(1, 40) }))
        y += 22
        divider()

        add(32, draw: { [unowned self] r in self.symbol("rectangle.inset.filled", in: r, selected: s.whiteboard) },
            action: { s.whiteboard.toggle() })
        add(32, draw: { [unowned self] r in self.symbol("arrow.uturn.backward", in: r, selected: false) },
            action: { [weak self] in self?.controller?.undoActive() })
        add(32, draw: { [unowned self] r in self.symbol("trash", in: r, selected: false) },
            action: { [weak self] in self?.controller?.clearActive() })
        divider()
        add(32, draw: { [unowned self] r in self.symbol("gearshape", in: r, selected: false) },
            action: { [weak self] in self?.controller?.toggleSettingsFromPanel() })
        add(32, draw: { [unowned self] r in self.symbol("xmark.circle", in: r, selected: false) },
            action: { [weak self] in self?.controller?.exitDrawing() })
        return y + 6
    }

    override func draw(_ dirtyRect: NSRect) {
        let background = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        NSColor(white: 0.12, alpha: 0.92).setFill()
        background.fill()
        NSColor(white: 1, alpha: 0.15).setStroke()
        background.lineWidth = 1
        background.stroke()

        NSColor(white: 1, alpha: 0.35).setFill()
        NSBezierPath(roundedRect: CGRect(x: bounds.midX - 10, y: 7, width: 20, height: 4), xRadius: 2, yRadius: 2).fill()

        NSColor(white: 1, alpha: 0.12).setFill()
        for y in dividers { CGRect(x: 12, y: y - 0.5, width: bounds.width - 24, height: 1).fill() }

        for cell in cells { cell.draw(cell.rect) }
    }

    private func symbol(_ name: String, in r: CGRect, selected: Bool, size: CGFloat = 15) {
        if selected {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 2), xRadius: 7, yRadius: 7).fill()
        }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let s = image.size
        image.draw(in: CGRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func swatch(_ index: Int, in r: CGRect) {
        let d: CGFloat = 14
        let dot = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
        PalettePreset.drawDot(Settings.shared.palette[index], in: dot)
        if Settings.shared.colorIndex == index {
            NSColor.white.setStroke()
            let ring = NSBezierPath(ovalIn: dot.insetBy(dx: -3, dy: -3))
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        let p = convert(event.locationInWindow, from: nil)
        if let cell = cells.first(where: { $0.rect.contains(p) }) {
            cell.action()
            needsDisplay = true
        } else {
            window?.performDrag(with: event)
        }
    }

    /// 색 칸은 그 칸 색 바꾸기, 나머지 자리는 설정 패널.
    override func rightMouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let secondary = cells.first(where: { $0.rect.contains(p) })?.secondary {
            secondary()
        } else {
            controller?.toggleSettingsFromPanel()
        }
    }
}
