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

    override func orderOut(_ sender: Any?) {
        toolView?.dismissPopups()
        super.orderOut(sender)
    }

    private var toolView: ToolPanelView? { contentView?.subviews.first as? ToolPanelView }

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


/// 도구 패널. 아이콘만으로는 처음 보는 사람이 모르니, 커서를 올리면 옆 말풍선에 이름·단축키·한 줄 설명을 바로 띄운다.
/// 도형 여섯 가지는 "도형" 버튼 하나로 묶고, 누르면 옆에 이름이 붙은 선택창을 연다.
final class ToolPanelView: NSView {
    private struct Cell {
        let rect: CGRect
        /// 말풍선 제목이자 손쉬운 사용 이름.
        let label: String
        /// 말풍선 둘째 줄.
        var detail: String? = nil
        /// 말풍선에 함께 보여 줄 단축키.
        var shortcut: ShortcutAction? = nil
        var isSelected: () -> Bool = { false }
        /// 누를 수 없는 칸(굵기 미리보기).
        var inert = false
        let draw: (CGRect) -> Void
        let action: () -> Void
        /// 오른쪽 클릭(또는 ⌃클릭) 동작.
        var secondary: (() -> Void)? = nil
        /// 눌러도 도형 선택창을 닫지 않는 칸(도형 버튼 자신).
        var keepsPicker = false

        func placed(at rect: CGRect) -> Cell {
            Cell(rect: rect, label: label, detail: detail, shortcut: shortcut, isSelected: isSelected, inert: inert,
                 draw: draw, action: action, secondary: secondary, keepsPicker: keepsPicker)
        }
    }

    private static let panelWidth: CGFloat = 88
    private static let margin: CGFloat = 8
    private weak var controller: AppController?
    private var cells: [Cell] = []
    /// 묶음 사이 구분선의 y.
    private var dividers: [CGFloat] = []
    private var hovered: Int?
    private var pressed: Int?
    private var shapesCell: Int?
    private let bubble = HintBubble()
    private lazy var picker = ShapePicker { [weak self] in self?.needsDisplay = true }

    init(controller: AppController) {
        self.controller = controller
        super.init(frame: .zero)
        let height = buildCells()
        setFrameSize(CGSize(width: ToolPanelView.panelWidth, height: height))
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.didChange, object: nil)
        setAccessibilityElement(true)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(L("ScreenInk 도구", "ScreenInk tools"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func refresh() { needsDisplay = true }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 패널이 사라질 때 말풍선·선택창도 같이 닫는다.
    func dismissPopups() {
        bubble.orderOut(nil)
        picker.close()
    }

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
        /// 한 줄을 items.count칸으로 나눠 채운다.
        func row(_ height: CGFloat, _ items: [Cell]) {
            let w = inner / CGFloat(items.count)
            for (i, item) in items.enumerated() {
                cells.append(item.placed(at: CGRect(x: m + CGFloat(i) * w, y: y, width: w, height: height)))
            }
            y += height
        }
        func button(_ symbol: @escaping () -> String, _ label: String, _ detail: String? = nil, _ shortcut: ShortcutAction? = nil,
                    size: CGFloat = 15, selected: @escaping () -> Bool = { false }, action: @escaping () -> Void) -> Cell {
            Cell(rect: .zero, label: label, detail: detail, shortcut: shortcut, isSelected: selected,
                 draw: { [unowned self] r in self.symbol(symbol(), in: r, size: size) }, action: action)
        }
        func tool(_ tool: Tool) -> Cell {
            button({ tool.symbol }, tool.name, tool.tip, ShortcutAction(rawValue: tool.rawValue),
                   selected: { s.tool == tool }) { s.tool = tool }
        }

        // 도구: 두 칸씩 네 줄. 도형 여섯 가지는 한 칸.
        var shapes = Cell(rect: .zero, label: L("도형", "Shapes"),
                          detail: L("선·화살표·사각형·원 · 누르면 골라", "Lines, arrows, rectangles, circles · click to choose"),
                          isSelected: { s.tool.isShape },
                          draw: { [unowned self] r in
                              self.symbol((s.tool.isShape ? s.tool : s.lastShape).symbol, in: r, size: 15)
                              self.moreMark(in: r)
                          },
                          action: { [weak self] in self?.toggleShapePicker() })
        shapes.keepsPicker = true
        let toolCells = [tool(.pen), tool(.highlighter), tool(.laser), shapes, tool(.text), tool(.number), tool(.eraser), tool(.hand)]
        for i in stride(from: 0, to: toolCells.count, by: 2) {
            if toolCells[i].label == shapes.label || toolCells[i + 1].label == shapes.label {
                shapesCell = cells.count + (toolCells[i].label == shapes.label ? 0 : 1)
            }
            row(36, [toolCells[i], toolCells[i + 1]])
        }
        divider()

        // 화면 모드: 스포트라이트·화이트보드·그림 고정
        row(30, [
            button({ "flashlight.on.fill" }, ShortcutAction.flashlight.title,
                   L("그리는 동안 커서 주변만 밝게 비춰", "Dims everything but the area around the cursor"), .flashlight, size: 13,
                   selected: { s.flashlight }) { s.flashlight.toggle() },
            button({ "rectangle.inset.filled" }, ShortcutAction.whiteboard.title,
                   L("흰 바탕을 깔고 그 위에 그려", "Draw on a white sheet"), .whiteboard, size: 13,
                   selected: { s.whiteboard }) { s.whiteboard.toggle() },
            button({ s.ghost ? "pin.fill" : "pin" }, L("그림 고정", "Pin drawings"),
                   L("켜 두면 그리기를 끝내도 그림이 남아 · 그동안 클릭은 아래 앱으로", "Drawings stay after you stop drawing · clicks go to the app below"),
                   .toggleGhost, size: 13, selected: { s.ghost }) { [weak self] in self?.controller?.toggleGhost() },
        ])
        divider()

        // 색: 네 칸씩 두 줄. 고른 색을 한 번 더 누르면 색을 바꾼다.
        let swatches: [Cell] = (0..<Settings.slotCount).map { index in
            Cell(rect: .zero, label: L("색 \(index + 1)", "Color \(index + 1)"),
                 detail: L("한 번 더 누르면 색을 바꿔", "Click again to change it"),
                 shortcut: ShortcutAction(rawValue: "color\(index + 1)"),
                 isSelected: { s.colorIndex == index },
                 draw: { [unowned self] r in self.swatch(index, in: r) },
                 action: {
                     if s.colorIndex == index { ColorEditor.shared.edit(slot: index) } else { s.colorIndex = index }
                 },
                 secondary: { ColorEditor.shared.edit(slot: index) })
        }
        row(24, Array(swatches[0..<4]))
        row(24, Array(swatches[4..<8]))
        y += 4

        // 굵기: − 미리보기 +
        row(30, [
            button({ "minus" }, ShortcutAction.widthDown.title, L("⌥+스크롤로도 바꿀 수 있어", "⌥+scroll works too"), .widthDown, size: 11) {
                [weak self] in self?.controller?.adjustActiveSize(-1)
            },
            Cell(rect: .zero, label: ToolPanelView.sizeLabel, inert: true, draw: { [unowned self] r in self.sizePreview(in: r) }, action: {}),
            button({ "plus" }, ShortcutAction.widthUp.title, L("⌥+스크롤로도 바꿀 수 있어", "⌥+scroll works too"), .widthUp, size: 11) {
                [weak self] in self?.controller?.adjustActiveSize(1)
            },
        ])
        divider()

        row(36, [
            button({ "arrow.uturn.backward" }, ShortcutAction.undo.title, nil, .undo) { [weak self] in self?.controller?.undoActive() },
            button({ "arrow.uturn.forward" }, ShortcutAction.redo.title, nil, .redo) { [weak self] in self?.controller?.redoActive() },
        ])
        divider()
        row(36, [
            button({ "trash" }, ShortcutAction.clear.title, nil, .clear, size: 14) { [weak self] in self?.controller?.clearActive() },
            button({ "gearshape" }, L("설정", "Settings"), L("색·레이저 꾸미기·단축키", "Colors, laser style, shortcuts"), .settings, size: 14) {
                [weak self] in self?.controller?.toggleSettingsFromPanel()
            },
            button({ "xmark" }, ShortcutAction.exit.title, nil, .exit, size: 13) { [weak self] in self?.controller?.exitDrawing() },
        ])
        return y + m
    }

    /// 누를 수 없는 굵기 미리보기 칸의 이름.
    static let sizeLabel = L("지금 굵기", "Current size")

    // MARK: 도형 선택창

    private func toggleShapePicker() {
        let s = Settings.shared
        if picker.isVisible {
            picker.close()
            return
        }
        // 누르자마자 아이콘에 보이는 도형으로 바꾸고, 옆에 다른 도형을 고를 창을 연다.
        if !s.tool.isShape { s.tool = s.lastShape }
        guard let window, let i = shapesCell else { return }
        bubble.orderOut(nil)
        let cellOnScreen = window.convertToScreen(convert(cells[i].rect, to: nil))
        picker.show(beside: window, cell: cellOnScreen)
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
            } else if hovered == i, !cell.inert {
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

    /// 오른쪽 아래 작은 삼각형: 누르면 더 고를 것이 있다는 표시.
    private func moreMark(in r: CGRect) {
        let corner = CGPoint(x: r.maxX - 6, y: r.maxY - 6)
        let path = NSBezierPath()
        path.move(to: corner)
        path.line(to: CGPoint(x: corner.x - 6, y: corner.y))
        path.line(to: CGPoint(x: corner.x, y: corner.y - 6))
        path.close()
        NSColor(white: 1, alpha: 0.6).setFill()
        path.fill()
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

    /// 지금 도구의 크기: 펜은 굵기 점, 지우개·스포트라이트는 테두리 원.
    private func sizePreview(in r: CGRect) {
        let s = Settings.shared
        let ring: Bool
        let d: CGFloat
        if s.flashlight {
            ring = true; d = 6 + (s.flashlightRadius - 30) / 770 * 16
        } else if s.tool == .eraser {
            ring = true; d = 6 + (s.eraserRadius - 4) / 146 * 16
        } else if s.tool == .highlighter {
            let w = min(s.width, 80) / 80 * 20 + 2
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

    // MARK: 말풍선·손쉬운 사용

    private func showBubble(for i: Int) {
        guard let window, !picker.isVisible, cells.indices.contains(i), !cells[i].inert else {
            bubble.orderOut(nil)
            return
        }
        let cell = cells[i]
        let key = cell.shortcut.flatMap { Shortcuts.shared.combo(for: $0)?.display }
        let rect = window.convertToScreen(convert(cell.rect, to: nil))
        bubble.show(title: cell.label, key: key, detail: cell.detail, beside: window, cell: rect)
    }

    override func accessibilityChildren() -> [Any]? {
        cells.enumerated().compactMap { i, cell in
            guard !cell.inert else { return nil }
            let element = ToolCellElement()
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(cell.label)
            if let detail = cell.detail { element.setAccessibilityHelp(detail) }
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(cell.rect)
            if cell.isSelected() { element.setAccessibilityValue(L("선택됨", "Selected")) }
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
        guard i != hovered else { return }
        hovered = i
        needsDisplay = true
        if let i { showBubble(for: i) } else { bubble.orderOut(nil) }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        bubble.orderOut(nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        if let i = index(at: event), !cells[i].inert {
            pressed = i
            needsDisplay = true
        } else {
            bubble.orderOut(nil)
            window?.performDrag(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; needsDisplay = true }
        guard let i = pressed, index(at: event) == i else { return }
        if !cells[i].keepsPicker { picker.close() }
        cells[i].action()
        // 눌러서 바뀐 상태(예: 그림 고정 켬)를 말풍선에도 반영한다.
        if hovered == i { showBubble(for: i) }
    }

    /// 색 칸은 그 칸 색 바꾸기, 나머지 자리는 설정 패널.
    override func rightMouseDown(with event: NSEvent) {
        picker.close()
        if let i = index(at: event), let secondary = cells[i].secondary {
            secondary()
        } else {
            controller?.toggleSettingsFromPanel()
        }
    }
}

/// 도구 패널 옆에 띄우는 작은 창의 공통 바탕: 어두운 반투명 재질, 둥근 모서리, 도구 패널보다 한 층 위.
class PanelPopup: NSPanel {
    let material = NSVisualEffectView()

    init(radius: CGFloat) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.appearance = NSAppearance(named: .darkAqua)
        material.wantsLayer = true
        material.layer?.cornerRadius = radius
        material.layer?.masksToBounds = true
        contentView = material
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 2)
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 패널 오른쪽(화면이 모자라면 왼쪽)에 cell과 높이를 맞춰 놓는다.
    func place(size: CGSize, beside panel: NSWindow, cell: CGRect) {
        let area = (panel.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        var x = panel.frame.maxX + 8
        if x + size.width > area.maxX { x = panel.frame.minX - 8 - size.width }
        let frame = ToolPanel.fit(CGRect(x: x, y: cell.midY - size.height / 2, width: size.width, height: size.height), in: area)
        setFrame(frame, display: true)
    }
}

/// 도구 패널 칸에 커서를 올리면 바로 뜨는 말풍선: 이름과 단축키, 그 아래 한 줄 설명.
final class HintBubble: PanelPopup {
    private let text = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(radius: 8)
        ignoresMouseEvents = true
        text.preferredMaxLayoutWidth = 240
        text.isSelectable = false
        material.addSubview(text)
    }

    func show(title: String, key: String?, detail: String?, beside panel: NSWindow, cell: CGRect) {
        let body = NSMutableAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white,
        ])
        if let key {
            body.append(NSAttributedString(string: "   " + key, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.55),
            ]))
        }
        if let detail {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacingBefore = 3
            body.append(NSAttributedString(string: "\n" + detail, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 1, alpha: 0.72), .paragraphStyle: style,
            ]))
        }
        text.attributedStringValue = body
        let size = text.fittingSize
        text.frame = CGRect(x: 10, y: 7, width: size.width, height: size.height)
        place(size: CGSize(width: size.width + 20, height: size.height + 14), beside: panel, cell: cell)
        orderFrontRegardless()
    }
}

/// 도형 선택창: 여섯 도형을 이름과 함께 두 줄로 보여 주고, 아래에 사각형·원의 속 채우기를 둔다.
/// 도형을 고르면 닫힌다. 바깥을 누르거나 다른 도구를 누르면 닫힌다.
final class ShapePicker: PanelPopup {
    private let content: ShapePickerView
    private var monitor: Any?

    init(onChange: @escaping () -> Void) {
        content = ShapePickerView(onChange: onChange)
        super.init(radius: 12)
        content.frame = CGRect(origin: .zero, size: content.fittingSize)
        material.addSubview(content)
        content.onPick = { [weak self] in self?.close() }
    }

    func show(beside panel: NSWindow, cell: CGRect) {
        content.needsDisplay = true
        place(size: content.frame.size, beside: panel, cell: cell)
        orderFrontRegardless()
        guard monitor == nil else { return }
        // 캔버스에 그리기 시작하거나 다른 창을 누르면 닫는다. 도구 패널 안의 클릭은 패널이 알아서 처리한다.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in
            MainActor.assumeIsolated {
                guard let self, event.window !== self, event.window !== panel else { return }
                self.close()
            }
            return event
        }
    }

    override func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        orderOut(nil)
    }
}

private final class ShapePickerView: NSView {
    private struct Option {
        let rect: CGRect
        let symbol: String
        let title: String
        let key: () -> String?
        let isSelected: () -> Bool
        let action: () -> Void
    }

    var onPick: () -> Void = {}
    private let onChange: () -> Void
    private var options: [Option] = []
    private var hovered: Int?
    private var captionY: CGFloat = 0
    private static let width: CGFloat = 268

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        let s = Settings.shared
        let pad: CGFloat = 8
        let column = (ShapePickerView.width - pad * 2) / 2
        var y = pad
        for (i, tool) in Tool.shapes.enumerated() {
            let rect = CGRect(x: pad + CGFloat(i % 2) * column, y: y, width: column, height: 34)
            let key = { ShortcutAction(rawValue: tool.rawValue).flatMap { Shortcuts.shared.combo(for: $0)?.display } }
            options.append(Option(rect: rect, symbol: tool.symbol, title: tool.name, key: key,
                                  isSelected: { s.tool == tool }, action: { [weak self] in
                                      s.tool = tool
                                      self?.onPick()
                                  }))
            if i % 2 == 1 { y += 34 }
        }
        y += 6
        captionY = y
        y += 20
        let third = (ShapePickerView.width - pad * 2) / 3
        for (i, fill) in ShapeFill.allCases.enumerated() {
            options.append(Option(rect: CGRect(x: pad + CGFloat(i) * third, y: y, width: third, height: 44),
                                  symbol: fill.symbol, title: fill.title, key: { nil },
                                  isSelected: { s.shapeFill == fill }, action: { [weak self] in
                                      s.shapeFill = fill
                                      self?.needsDisplay = true
                                  }))
        }
        y += 44 + pad
        setFrameSize(CGSize(width: ShapePickerView.width, height: y))
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: Settings.didChange, object: nil)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("도형", "Shapes"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func refresh() { needsDisplay = true }

    override var isFlipped: Bool { true }
    override var fittingSize: NSSize { frame.size }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.18).setFill()
        bounds.fill()
        let caption = L("속 채우기 (사각형·원)", "Fill (rectangles and circles)") as NSString
        caption.draw(at: CGPoint(x: 12, y: captionY + 3), withAttributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: NSColor(white: 1, alpha: 0.55),
        ])
        for (i, option) in options.enumerated() {
            let box = option.rect.insetBy(dx: 2, dy: 2)
            let shape = NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7)
            if option.isSelected() {
                NSColor.controlAccentColor.setFill()
                shape.fill()
            } else if hovered == i {
                NSColor(white: 1, alpha: 0.1).setFill()
                shape.fill()
            }
            let isFill = i >= Tool.shapes.count
            let config = NSImage.SymbolConfiguration(pointSize: isFill ? 13 : 14, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor(white: 1, alpha: 0.92)]))
            let image = NSImage(systemSymbolName: option.symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: isFill ? 10 : 12, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.92),
            ]
            let title = option.title as NSString
            let titleSize = title.size(withAttributes: titleAttrs)
            if isFill {
                // 위에 아이콘, 아래에 이름
                if let image {
                    let s = image.size
                    image.draw(in: CGRect(x: box.midX - s.width / 2, y: box.minY + 6, width: s.width, height: s.height),
                               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
                title.draw(at: CGPoint(x: box.midX - titleSize.width / 2, y: box.maxY - titleSize.height - 4), withAttributes: titleAttrs)
            } else {
                if let image {
                    let s = image.size
                    image.draw(in: CGRect(x: box.minX + 16 - s.width / 2, y: box.midY - s.height / 2, width: s.width, height: s.height),
                               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
                title.draw(at: CGPoint(x: box.minX + 32, y: box.midY - titleSize.height / 2), withAttributes: titleAttrs)
                if let key = option.key() as NSString? {
                    let keyAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.5),
                    ]
                    let keySize = key.size(withAttributes: keyAttrs)
                    key.draw(at: CGPoint(x: box.maxX - keySize.width - 8, y: box.midY - keySize.height / 2), withAttributes: keyAttrs)
                }
            }
        }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func index(at event: NSEvent) -> Int? {
        let p = convert(event.locationInWindow, from: nil)
        return options.firstIndex { $0.rect.contains(p) }
    }

    override func mouseMoved(with event: NSEvent) {
        let i = index(at: event)
        if i != hovered { hovered = i; needsDisplay = true }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let i = index(at: event) else { return }
        options[i].action()
        onChange()
    }

    override func accessibilityChildren() -> [Any]? {
        options.map { option in
            let element = ToolCellElement()
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(option.title)
            element.setAccessibilityParent(self)
            element.setAccessibilityFrameInParentSpace(option.rect)
            if option.isSelected() { element.setAccessibilityValue(L("선택됨", "Selected")) }
            element.press = { [weak self] in
                option.action()
                self?.onChange()
            }
            return element
        }
    }
}
