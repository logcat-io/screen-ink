import AppKit

@MainActor
protocol CanvasHost: AnyObject {
    func exitDrawing()
    func canvasWantsKey(_ canvas: CanvasView)
    func toggleSettingsFromPanel()
    func clearAllScreens()
    /// 스크롤을 아래 앱으로 넘긴다(⌥ 없이 스크롤했을 때).
    func passScroll(from canvas: CanvasView)
    /// ⌘S: 이 화면을 저장하고 설정 패널의 일괄 저장과 같은 안내(Finder 보기·실패 이유)를 띄운다.
    func saveScreen(_ canvas: CanvasView)
}

/// 화면 하나를 덮는 투명 캔버스. 그림·입력·실행 취소·내보내기를 맡는다.
final class CanvasView: NSView, NSTextFieldDelegate {
    weak var host: CanvasHost?

    private(set) var items: [Item] = []
    /// 레이저로 그린 획과 점마다 그린 시각. 실행 취소·지우개·이동·내보내기 대상이 아니다.
    private var fading: [(item: Item, times: [TimeInterval], look: LaserLook)] = []
    /// 지금 긋는 레이저 획의 꾸밈. 누르는 순간 정해서, 설정을 바꿔도 이미 그은 획은 그대로다.
    private var currentLook = LaserLook.current
    /// 레이저로 지금 그리고 있는 획의 점별 시각. 펜으로 그리는 중이면 비어 있다.
    private var currentTimes: [TimeInterval] = []
    /// 레이저 효과(별·눈·반짝이) 입자와, 지금 긋는 레이저 획의 길이·다음 입자까지 남은 거리.
    private var particles: [Particle] = []
    private var lastParticleTick: TimeInterval = 0
    private var laserLength: CGFloat = 0
    private var emitCarry: CGFloat = 0
    var particleCount: Int { particles.count }
    var fadingCount: Int { fading.count }
    private var undoStack: [[Item]] = []
    private var redoStack: [[Item]] = []

    private var current: Item?
    private var dragStart: CGPoint = .zero
    private var lastDrag: CGPoint = .zero
    private var handIndex: Int?
    private var erasing = false
    private var erasedThisGesture = false
    private var penEraserEnd = false
    private var exporting = false
    private var editor: NSTextField?
    /// −/+로 굵기를 바꾼 직후 커서에 크기 미리보기를 띄울 마감 시각.
    private var sizeHintUntil: TimeInterval = 0
    private var sizeHintVisible = false
    /// 단축키로 무언가 바꿨을 때 커서 옆에 잠깐 띄우는 한 줄.
    private var hintText: String?
    private var hintUntil: TimeInterval = 0

    /// 창 좌표의 마우스 위치. 이 화면 밖이면 nil. AppController의 타이머가 갱신한다.
    /// 커서 링처럼 커서만 따라다니는 장식이면 옛 자리와 새 자리만 다시 그린다. 화면 전체를 60Hz로 다시 그리지 않으려고.
    var mouse: CGPoint? {
        didSet {
            guard mouse != oldValue, needsPointerRedraw else { return }
            if settings.flashlight || hintText != nil || sizeHintVisible {
                needsDisplay = true
                return
            }
            let r = max(CanvasView.haloRadius, drawingActive && settings.tool == .eraser ? settings.eraserRadius : 0) + 3
            for p in [oldValue, mouse].compactMap({ $0 }) {
                setNeedsDisplay(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            }
        }
    }

    static let haloRadius: CGFloat = 28

    /// 그림을 보여 주는 상태(그리기 모드 또는 그림 고정). false면 커서 링만 그린다.
    var showsDrawings = true {
        didSet { if showsDrawings != oldValue { needsDisplay = true } }
    }

    /// 입력을 받는 상태(그리기 모드 또는 그림 고정 중 ⌃를 누른 동안).
    var drawingActive = false {
        didSet {
            guard drawingActive != oldValue else { return }
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }

    private var settings: Settings { .shared }

    private var needsPointerRedraw: Bool {
        settings.halo || settings.flashlight || (drawingActive && settings.tool == .eraser)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: Settings.didChange, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func settingsChanged() {
        if editor != nil, settings.tool != .text { commitText() }
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    /// 레이저 획이 시작하는 색. 그라데이션이면 첫 색, "지금 색"이면 고른 색.
    static var laserStartColor: NSColor {
        let gradient = LaserGradient.find(Settings.shared.laserGradient)
        return gradient.isSolid ? Settings.shared.color : gradient.color(at: 0, fallback: Settings.shared.color)
    }

    private static var laserCursorCache: (key: String, cursor: NSCursor)?

    /// 레이저 도구의 커서: 십자 대신 레이저 색의 점. 흰 테두리와 옅은 어두운 테두리를 둘러 밝은 화면·어두운 화면 어디서나 보인다.
    static func laserCursor(_ color: NSColor) -> NSCursor {
        let key = color.hexString
        if let cached = laserCursorCache, cached.key == key { return cached.cursor }
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let dot = rect.insetBy(dx: 4, dy: 4)
            NSColor(white: 0, alpha: 0.35).setFill()
            NSBezierPath(ovalIn: dot.insetBy(dx: -3, dy: -3)).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: dot.insetBy(dx: -2, dy: -2)).fill()
            color.withAlphaComponent(1).setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        let cursor = NSCursor(image: image, hotSpot: NSPoint(x: size / 2, y: size / 2))
        laserCursorCache = (key, cursor)
        return cursor
    }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        guard drawingActive else { return }
        switch settings.tool {
        case .text: addCursorRect(bounds, cursor: .iBeam)
        case .hand: addCursorRect(bounds, cursor: .openHand)
        case .laser: addCursorRect(bounds, cursor: CanvasView.laserCursor(CanvasView.laserStartColor))
        default: addCursorRect(bounds, cursor: .crosshair)
        }
    }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
        // 그리기·그림 고정이 다 꺼져 있고 커서 링만 켜져 있으면 링 하나만 그린다(클릭은 전부 통과).
        if !showsDrawings, !exporting {
            if settings.halo, let m = mouse { drawHalo(at: m) }
            return
        }
        if !exporting {
            // 알파가 0인 픽셀은 클릭이 아래 창으로 빠지므로, 보이지 않을 만큼만 칠해 입력을 받는다.
            NSColor(white: 0, alpha: 0.004).setFill()
            bounds.fill()
        }
        if settings.whiteboard {
            NSColor.white.setFill()
            bounds.fill()
        }
        for item in items { item.draw() }
        drawFading()
        if let current, !currentTimes.isEmpty, !exporting {
            drawFadingStroke(current, times: currentTimes, look: currentLook, now: ProcessInfo.processInfo.systemUptime)
        } else {
            current?.draw()
        }
        drawParticles()
        guard !exporting else { return }
        if let hintText {
            let m = mouse ?? CGPoint(x: bounds.midX, y: bounds.midY)
            drawLabel(hintText, at: CGPoint(x: m.x + 18, y: m.y - 30), size: 12)
        }
        drawPointerDecorations()
    }

    /// 스포트라이트는 그리는 동안에만 화면을 어둡게 한다. 그림 고정으로 그림만 남아 있을 때는 클릭이 아래 앱으로 가므로 가리지 않는다.
    private var flashlightVisible: Bool { settings.flashlight && drawingActive }

    private func drawPointerDecorations() {
        guard let m = mouse else {
            if flashlightVisible {
                NSColor(white: 0, alpha: 0.65).setFill()
                bounds.fill(using: .sourceOver)
            }
            return
        }
        if drawingActive, settings.tool == .eraser {
            let r = settings.eraserRadius
            let circle = NSBezierPath(ovalIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2))
            NSColor(white: 1, alpha: 0.25).setFill()
            circle.fill()
            NSColor.gray.setStroke()
            circle.lineWidth = 1
            circle.stroke()
        }
        if sizeHintVisible, !settings.flashlight, settings.tool != .eraser {
            drawSizeHint(at: m)
        }
        if settings.halo { drawHalo(at: m) }
        if flashlightVisible {
            let r = settings.flashlightRadius
            let shade = NSBezierPath(rect: bounds)
            shade.appendOval(in: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2))
            shade.windingRule = .evenOdd
            NSColor(white: 0, alpha: 0.65).setFill()
            shade.fill()
        }
    }

    /// 커서 위치에 지금 굵기만 한 점과 숫자를 그린다.
    private func drawSizeHint(at m: CGPoint) {
        let highlighter = settings.tool == .highlighter
        let d = highlighter ? settings.width : max(settings.width, 2)
        let dot = CGRect(x: m.x - d / 2, y: m.y - d / 2, width: d, height: d)
        // 형광펜은 실제로 칠해질 너비와 투명도의 네모, 펜은 굵기만 한 점.
        let mark = highlighter ? NSBezierPath(rect: dot) : NSBezierPath(ovalIn: dot)
        (highlighter ? Item.highlightColor(settings.color) : settings.color).setFill()
        mark.fill()
        let ring = highlighter ? NSBezierPath(rect: dot.insetBy(dx: -3, dy: -3)) : NSBezierPath(ovalIn: dot.insetBy(dx: -3, dy: -3))
        NSColor(white: 1, alpha: 0.9).setStroke()
        ring.lineWidth = 1.5
        ring.stroke()
        drawLabel("\(Int(d.rounded()))pt", at: CGPoint(x: m.x + d / 2 + 8, y: m.y - 9), size: 11)
    }

    /// 어두운 둥근 상자에 흰 글씨 한 줄. origin은 상자의 왼쪽 아래.
    private func drawLabel(_ text: String, at origin: CGPoint, size: CGFloat) {
        let label = text as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let textSize = label.size(withAttributes: attrs)
        var box = CGRect(x: origin.x, y: origin.y, width: textSize.width + 12, height: textSize.height + 6)
        // 화면 오른쪽·아래로 넘치면 안쪽으로 당긴다.
        box.origin.x = min(box.minX, bounds.maxX - box.width - 8)
        box.origin.y = max(box.minY, bounds.minY + 8)
        NSColor(white: 0.1, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        label.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attrs)
    }

    /// 커서 옆에 잠깐 알림을 띄운다.
    func showHint(_ text: String, duration: TimeInterval = 1.2) {
        hintText = text
        hintUntil = ProcessInfo.processInfo.systemUptime + duration
        needsDisplay = true
    }

    /// 커서 링: 옅게 채운 원에 또렷한 테두리. 밝은 화면에서도 어두운 화면에서도 보이게 바깥에 어두운 실선을 한 겹 더 두른다.
    private func drawHalo(at m: CGPoint) {
        let r = CanvasView.haloRadius - 2
        let circle = CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)
        CanvasView.ringColor.withAlphaComponent(0.16).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let outer = NSBezierPath(ovalIn: circle.insetBy(dx: -1.25, dy: -1.25))
        outer.lineWidth = 1
        NSColor(white: 0, alpha: 0.28).setStroke()
        outer.stroke()
        let ring = NSBezierPath(ovalIn: circle)
        ring.lineWidth = 2.5
        CanvasView.ringColor.withAlphaComponent(0.95).setStroke()
        ring.stroke()
    }

    static let ringColor = NSColor(srgbRed: 1, green: 0.78, blue: 0.2, alpha: 1)

    // MARK: - 마우스·펜

    private func pressure(_ event: NSEvent) -> CGFloat {
        event.subtype == .tabletPoint ? max(0.05, CGFloat(event.pressure)) : 1
    }

    override func tabletProximity(with event: NSEvent) {
        penEraserEnd = event.isEnteringProximity && event.pointingDeviceType == .eraser
    }

    override func mouseDown(with event: NSEvent) {
        if window?.isKeyWindow == false { host?.canvasWantsKey(self) }
        if editor != nil {
            commitText()
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        if settings.tool == .eraser || penEraserEnd {
            beginErasing(at: p)
            return
        }
        dragStart = p
        lastDrag = p
        switch settings.tool {
        case .pen, .laser:
            current = Item(shape: .stroke(points: [p], pressures: [pressure(event)], arrow: false),
                           color: settings.color, width: settings.width)
            currentTimes = settings.tool == .laser ? [ProcessInfo.processInfo.systemUptime] : []
            laserLength = 0
            emitCarry = 0
            currentLook = .current
        case .highlighter:
            current = Item(shape: .highlight(points: [p]), color: settings.color, width: settings.width)
        case .line, .arrow, .rect, .roundRect, .circle, .ellipse:
            current = shapeItem(from: p, to: p, modifiers: [])
        case .text:
            beginText(at: p)
        case .number:
            addBadge(at: p)
        case .hand:
            handIndex = items.lastIndex { $0.hit(p, tolerance: 6) }
            if handIndex != nil {
                pushUndo()
                NSCursor.closedHand.set()
            }
        case .eraser:
            break
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        mouse = p
        if erasing {
            erase(at: p)
            return
        }
        switch settings.tool {
        case .pen, .laser:
            guard var item = current, case let .stroke(points, pressures, _) = item.shape else { return }
            if let last = points.last, hypot(last.x - p.x, last.y - p.y) < 0.8 { return }
            item.shape = .stroke(points: points + [p], pressures: pressures + [pressure(event)], arrow: false)
            current = item
            if !currentTimes.isEmpty {
                currentTimes.append(ProcessInfo.processInfo.systemUptime)
                if let last = points.last {
                    emitParticles(from: last, to: p, startLength: laserLength)
                    laserLength += hypot(p.x - last.x, p.y - last.y)
                }
            }
        case .highlighter:
            guard var item = current, case let .highlight(points) = item.shape, let first = points.first else { return }
            if event.modifierFlags.contains(.shift) {
                // Shift: 누른 점에서 수평·수직·45° 곧은 줄. 글줄 밑에 긋기 좋다.
                let step: CGFloat = .pi / 4
                let angle = (atan2(p.y - first.y, p.x - first.x) / step).rounded() * step
                let length = hypot(p.x - first.x, p.y - first.y)
                item.shape = .highlight(points: [first, CGPoint(x: first.x + length * cos(angle), y: first.y + length * sin(angle))])
            } else {
                if let last = points.last, hypot(last.x - p.x, last.y - p.y) < 1 { return }
                item.shape = .highlight(points: points + [p])
            }
            current = item
        case .line, .arrow, .rect, .roundRect, .circle, .ellipse:
            current = shapeItem(from: dragStart, to: p, modifiers: event.modifierFlags)
        case .hand:
            guard let i = handIndex, items.indices.contains(i) else { return }
            items[i].offset(dx: p.x - lastDrag.x, dy: p.y - lastDrag.y)
            lastDrag = p
        default:
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            current = nil
            currentTimes = []
            handIndex = nil
            erasing = false
            needsDisplay = true
        }
        if erasing { return }
        guard var item = current else { return }
        switch item.shape {
        case let .stroke(points, pressures, _):
            // ⌥를 누른 채 펜을 떼면 끝에 화살촉을 붙인다(Quick Arrow).
            item.shape = .stroke(points: points, pressures: pressures,
                                 arrow: event.modifierFlags.contains(.option) && points.count > 1)
        case let .line(a, b, _):
            if hypot(b.x - a.x, b.y - a.y) < 3 { return }
        case let .rect(r), let .roundedRect(r), let .ellipse(r):
            if r.width < 3, r.height < 3 { return }
        default:
            break
        }
        if case let .stroke(points, _, _) = item.shape, !currentTimes.isEmpty, currentTimes.count == points.count {
            fading.append((item, currentTimes, currentLook))
            needsDisplay = true
        } else {
            add(item)
        }
    }

    /// 남는 그림을 추가한다. 실행 취소 기록에 들어간다.
    private func add(_ item: Item) {
        pushUndo()
        items.append(item)
        needsDisplay = true
    }

    private func fadeAlpha(finishedAt: TimeInterval, now: TimeInterval) -> CGFloat {
        let elapsed = now - finishedAt - settings.fadeDelay
        guard elapsed > 0 else { return 1 }
        return CGFloat(max(0, 1 - elapsed / settings.fadeDuration))
    }

    /// 점마다 시각이 있는 펜 획을 꼬리부터 흐리고 가늘게 그린다.
    /// 같은 투명도 단계의 구간을 한 경로로 묶어 그려서, 구간 이음매마다 진한 점이 찍히지 않게 한다.
    /// 레이저 획 하나. 점마다 그린 시각에 따라 흐려지고 가늘어지며, 그라데이션이면 점마다 색이 이어서 바뀐다.
    ///
    /// 점 사이 짧은 구간을 하나씩 긋되, 투명 레이어 안에서 덮어쓰기(copy)로 그린다.
    /// 구간마다 앞 구간까지 한 칸 겹쳐 긋고 끝은 평평하게 둔다. 겹친 자리는 새 구간이 덮으니 진해지지 않고,
    /// 평평한 끝이 이미 칠해진 곳 안에 떨어져서 틈(머리카락 같은 선)도, 둥근 끝의 비늘 무늬도 안 생긴다.
    /// 색·진하기는 구간마다 조금씩만 달라서 이어 붙인 티가 안 난다. 둥근 끝은 획의 처음과 끝에만 찍는다.
    /// 화면에 남은(아직 다 안 사라진) 점만 그리므로 구간 수는 많아야 백 개 남짓이다.
    private func drawFadingStroke(_ item: Item, times: [TimeInterval], look: LaserLook, now: TimeInterval) {
        guard case let .stroke(points, pressures, arrow) = item.shape, points.count == times.count,
              let ctx = NSGraphicsContext.current?.cgContext else { return }
        LaserStroke.draw(points: points, pressures: pressures, alphas: times.map { fadeAlpha(finishedAt: $0, now: now) },
                         arrow: arrow, width: item.width, color: item.color, look: look, in: ctx)
    }

    /// 지금 레이저 설정으로 획 위 거리 d 지점의 색.
    private func laserColor(at d: CGFloat) -> NSColor {
        let gradient = currentLook.gradient
        return gradient.isSolid ? settings.color : gradient.color(at: d / LaserGradient.period, fallback: settings.color)
    }

    /// a→b로 그은 만큼 효과 입자를 뿌린다. 간격을 넘긴 거리만큼만 만들어서 빨리 그어도 고르게 떨어진다.
    private func emitParticles(from a: CGPoint, to b: CGPoint, startLength: CGFloat) {
        let effect = settings.laserEffect
        guard effect != .none else { return }
        let spacing = effect.spacing
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        var travelled = spacing - emitCarry
        while travelled <= length, particles.count < 600 {
            let t = travelled / length
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            particles.append(Particle.make(effect, at: p, color: laserColor(at: startLength + travelled),
                                           width: settings.width, now: now))
            travelled += spacing
        }
        emitCarry = length - (travelled - spacing)
    }

    private func drawParticles() {
        guard !particles.isEmpty, !exporting else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let opacity = CGFloat(settings.laserOpacity)
        for particle in particles { particle.draw(now: now, opacity: opacity) }
    }

    private func drawFading() {
        guard !fading.isEmpty, !exporting else { return }
        let now = ProcessInfo.processInfo.systemUptime
        for entry in fading {
            drawFadingStroke(entry.item, times: entry.times, look: entry.look, now: now)
        }
    }

    /// AppController의 60Hz 타이머가 부른다. 다 사라진 것은 버리고, 사라지는 중이면 다시 그린다.
    func advanceFading() {
        let now = ProcessInfo.processInfo.systemUptime
        if !particles.isEmpty {
            let dt = CGFloat(min(max(now - lastParticleTick, 0), 0.05))
            for i in particles.indices { particles[i].step(dt, now: now) }
            particles.removeAll { now - $0.born >= $0.life }
            needsDisplay = true
        }
        lastParticleTick = now
        if hintText != nil, now >= hintUntil {
            hintText = nil
            needsDisplay = true
        }
        if sizeHintVisible, now >= sizeHintUntil {
            sizeHintVisible = false
            needsDisplay = true
        }
        // 그리는 중인 획도 꼬리가 사라지므로, 마우스를 멈추고 있어도 계속 다시 그린다.
        if let first = currentTimes.first, now - first > settings.fadeDelay { needsDisplay = true }
        guard !fading.isEmpty else { return }
        let limit = settings.fadeDelay + settings.fadeDuration
        let before = fading.count
        fading.removeAll { now - ($0.times.last ?? 0) >= limit }
        let anyFadingNow = fading.contains { now - ($0.times.first ?? 0) > settings.fadeDelay }
        if fading.count != before || anyFadingNow {
            needsDisplay = true
        }
    }

    /// 그냥 스크롤은 아래 앱으로 넘겨서 레이저로 가리키며 문서를 내릴 수 있게 한다. ⌥+스크롤은 굵기·크기 조절.
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.option) else {
            if let host { host.passScroll(from: self) }
            return
        }
        // ⌥를 누르면 macOS가 가로 스크롤로 바꿔 보내는 마우스가 있어 두 축 중 큰 쪽을 쓴다.
        let raw = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) ? event.scrollingDeltaY : event.scrollingDeltaX
        let step = raw * (event.hasPreciseScrollingDeltas ? 0.1 : 1)
        guard step != 0 else { return }
        if settings.flashlight {
            settings.flashlightRadius = (settings.flashlightRadius + step * 4).clamped(30, 800)
        } else if settings.tool == .eraser {
            settings.eraserRadius = (settings.eraserRadius + step).clamped(4, 150)
        } else {
            settings.width = settings.width + step * 0.5
            applyWidthToCurrent()
        }
    }

    /// −/+ 한 번. 그리는 중인 획·도형에도 바로 반영하고, 커서에 새 크기를 잠깐 보여 준다.
    /// 굵을수록 한 칸을 크게 잡아서 1→40을 너무 오래 누르지 않게 한다(오르내림이 서로 되돌아가게 맞춤).
    /// 그리는 중인 획에도 새 굵기를 바로 적용한다. 형광펜은 펜 굵기에서 너비를 다시 계산한다.
    private func applyWidthToCurrent() {
        current?.width = settings.width
    }

    func adjustSize(_ direction: CGFloat) {
        if settings.flashlight {
            settings.flashlightRadius = (settings.flashlightRadius + direction * 20).clamped(30, 800)
        } else if settings.tool == .eraser {
            settings.eraserRadius = (settings.eraserRadius + direction * 2).clamped(4, 150)
        } else {
            let w = settings.width.rounded()
            // 가늘 땐 1씩, 굵어질수록 크게. 형광펜은 처음부터 넓어서 2씩부터 시작한다.
            let small: CGFloat = settings.tool == .highlighter ? 20 : 10
            let step: CGFloat = direction > 0 ? (w < small ? 1 : w < small * 2 ? 2 : 4) : (w <= small ? 1 : w <= small * 2 ? 2 : 4)
            settings.width = w + direction * step * (settings.tool == .highlighter ? 2 : 1)
            applyWidthToCurrent()
        }
        sizeHintUntil = ProcessInfo.processInfo.systemUptime + 0.8
        sizeHintVisible = true
        needsDisplay = true
    }

    /// 선·도형 하나. Shift: 선은 45° 단위, 상자 도형은 정사각형·원. ⌥: 누른 점을 가운데로 두고 키운다.
    private func shapeItem(from a: CGPoint, to target: CGPoint, modifiers: NSEvent.ModifierFlags) -> Item {
        var b = target
        let tool = settings.tool
        let constrain = modifiers.contains(.shift) || tool == .circle
        if tool == .line || tool == .arrow {
            if modifiers.contains(.shift) {
                let step: CGFloat = .pi / 4
                let angle = (atan2(b.y - a.y, b.x - a.x) / step).rounded() * step
                let length = hypot(b.x - a.x, b.y - a.y)
                b = CGPoint(x: a.x + length * cos(angle), y: a.y + length * sin(angle))
            }
            return Item(shape: .line(from: a, to: b, arrow: tool == .arrow), color: settings.color, width: settings.width)
        }
        var dx = b.x - a.x, dy = b.y - a.y
        if constrain {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }
        let rect: CGRect
        if modifiers.contains(.option) {
            rect = CGRect(x: a.x - abs(dx), y: a.y - abs(dy), width: abs(dx) * 2, height: abs(dy) * 2)
        } else {
            rect = CGRect(x: min(a.x, a.x + dx), y: min(a.y, a.y + dy), width: abs(dx), height: abs(dy))
        }
        let shape: Item.Shape
        switch tool {
        case .rect: shape = .rect(rect)
        case .roundRect: shape = .roundedRect(rect)
        default: shape = .ellipse(rect)
        }
        return Item(shape: shape, color: settings.color, width: settings.width, fill: settings.shapeFill)
    }

    /// 오른쪽 버튼으로 끌면 어떤 도구에서든 지운다. 지우개로 바꿨다 돌아오지 않아도 된다.
    override func rightMouseDown(with event: NSEvent) {
        if window?.isKeyWindow == false { host?.canvasWantsKey(self) }
        commitText()
        cancelGesture()
        beginErasing(at: convert(event.locationInWindow, from: nil))
    }

    override func rightMouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        mouse = p
        if erasing { erase(at: p) }
    }

    override func rightMouseUp(with event: NSEvent) {
        erasing = false
        needsDisplay = true
    }

    private func beginErasing(at p: CGPoint) {
        erasing = true
        erasedThisGesture = false
        erase(at: p)
    }

    private func erase(at p: CGPoint) {
        let kept = items.filter { !$0.hit(p, tolerance: settings.eraserRadius) }
        guard kept.count != items.count else { return }
        if !erasedThisGesture {
            pushUndo()
            erasedThisGesture = true
        }
        items = kept
        needsDisplay = true
    }

    // MARK: - 키보드

    /// − / + 키(=, ⇧=, 키패드 포함)는 단축키 설정과 상관없이 늘 굵기를 바꾼다. 단축키에 걸어 둔 키가 먼저다.
    private static let sizeKeys: [UInt16: CGFloat] = [27: -1, 24: 1, 78: -1, 69: 1]

    override func keyDown(with event: NSEvent) {
        if let action = Shortcuts.shared.action(for: event) {
            perform(action)
            return
        }
        let mods = event.modifierFlags.intersection(KeyCombo.relevant)
        if let direction = CanvasView.sizeKeys[event.keyCode], mods.subtracting(.shift).isEmpty {
            adjustSize(direction)
        }
    }

    private func perform(_ action: ShortcutAction) {
        if let tool = action.tool {
            settings.tool = tool
            return
        }
        if let index = action.colorIndex {
            settings.colorIndex = index
            return
        }
        switch action {
        case .flashlight: settings.flashlight.toggle()
        case .shapeFill:
            let all = ShapeFill.allCases
            settings.shapeFill = all[((all.firstIndex(of: settings.shapeFill) ?? 0) + 1) % all.count]
            showHint(L("도형 채우기: ", "Shape fill: ") + settings.shapeFill.title)
        case .halo:
            settings.halo.toggle()
            showHint(settings.halo ? L("커서 링 켬", "Cursor ring on") : L("커서 링 끔", "Cursor ring off"))
        case .laserGlow:
            settings.laserGlow.toggle()
            showHint(settings.laserGlow ? L("네온 글로우 켬", "Neon glow on") : L("네온 글로우 끔", "Neon glow off"))
        case .laserColor:
            let all = LaserGradient.all
            let next = all[((all.firstIndex { $0.id == settings.laserGradient } ?? 0) + 1) % all.count]
            settings.laserGradient = next.id
            showHint(L("레이저 색: ", "Laser color: ") + next.name)
        case .laserEffect:
            let all = LaserEffect.allCases
            let next = all[((all.firstIndex(of: settings.laserEffect) ?? 0) + 1) % all.count]
            settings.laserEffect = next
            showHint(L("레이저 효과: ", "Laser effect: ") + next.title)
        case .clearAll: host?.clearAllScreens()
        case .settings: host?.toggleSettingsFromPanel()
        case .pickColor: ColorEditor.shared.edit(slot: settings.colorIndex)
        case .widthDown: adjustSize(-1)
        case .widthUp: adjustSize(1)
        case .whiteboard: settings.whiteboard.toggle()
        case .undo: undo()
        case .redo: redo()
        case .clear: clearAll()
        case .copy: copyDrawings()
        case .save: if let host { host.saveScreen(self) } else { saveSnapshot() }
        case .exit: host?.exitDrawing()
        default: break
        }
    }

    /// 번호 도구: 누른 자리에 이 화면의 다음 번호를 찍는다. 지우거나 실행 취소하면 남은 번호의 다음부터 다시 센다.
    var nextBadgeNumber: Int {
        items.reduce(0) { result, item in
            if case let .badge(n, _) = item.shape { return max(result, n) }
            return result
        } + 1
    }

    private func addBadge(at center: CGPoint) {
        add(Item(shape: .badge(nextBadgeNumber, center: center), color: settings.color, width: settings.width))
    }

    // MARK: - 실행 취소

    private func pushUndo() {
        undoStack.append(items)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// 누르고 있던 손짓을 버린다. 실행 취소·지우기로 그림 배열이 바뀌면 들고 있던 번호나 그리던 획이 어긋난다.
    private func cancelGesture() {
        current = nil
        currentTimes = []
        handIndex = nil
        erasing = false
        needsDisplay = true
    }

    func undo() {
        commitText()
        cancelGesture()
        guard let previous = undoStack.popLast() else { return NSSound.beep() }
        redoStack.append(items)
        items = previous
        needsDisplay = true
    }

    func redo() {
        cancelGesture()
        guard let next = redoStack.popLast() else { return NSSound.beep() }
        undoStack.append(items)
        items = next
        needsDisplay = true
    }

    func clearAll() {
        commitText()
        cancelGesture()
        fading.removeAll()
        particles.removeAll()
        needsDisplay = true
        guard !items.isEmpty else { return }
        pushUndo()
        items.removeAll()
        needsDisplay = true
    }

    // MARK: - 텍스트

    static func fontSize(for width: CGFloat) -> CGFloat { 14 + width * 2.5 }

    private func beginText(at p: CGPoint) {
        let size = CanvasView.fontSize(for: settings.width)
        let height = ceil(size * 1.35)
        let field = NSTextField(frame: CGRect(x: p.x, y: p.y - height / 2,
                                              width: max(120, bounds.maxX - p.x - 8), height: height))
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: size, weight: .semibold)
        field.textColor = settings.color
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = self
        addSubview(field)
        window?.makeFirstResponder(field)
        editor = field
    }

    func commitText() {
        guard let field = editor else { return }
        editor = nil
        let string = field.stringValue
        let size = field.font?.pointSize ?? CanvasView.fontSize(for: settings.width)
        let color = field.textColor ?? settings.color
        let frame = field.frame
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        guard !string.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let lineHeight = NSAttributedString(string: string, attributes: Item.textAttributes(size: size, color: color)).size().height
        add(Item(shape: .text(string, origin: CGPoint(x: frame.minX + 2, y: frame.maxY - lineHeight), size: size),
                          color: color, width: settings.width))
        needsDisplay = true
    }

    private func cancelText() {
        editor?.removeFromSuperview()
        editor = nil
        window?.makeFirstResponder(self)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            commitText()
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            cancelText()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ notification: Notification) { commitText() }

    // MARK: - 내보내기

    /// 그림만(화이트보드가 켜져 있으면 배경 포함) 투명 PNG로 렌더링한다. 화면 녹화 권한이 필요 없다.
    private func render() -> (image: NSImage, png: Data)? {
        commitText()
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        exporting = true
        cacheDisplay(in: bounds, to: rep)
        exporting = false
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return (image, png)
    }

    /// 메뉴의 copy: 셀렉터를 받지 않는다. 그래야 ⌘C를 다른 동작에 재지정해도 Edit 메뉴가 가로채지 않는다.
    enum SnapshotError: LocalizedError {
        case empty, renderFailed
        case writeFailed(Error)

        var errorDescription: String? {
            switch self {
            case .empty: return L("저장할 그림이 없어.", "There is nothing to save.")
            case .renderFailed: return L("그림을 이미지로 만들지 못했어.", "Couldn't render the drawing.")
            case let .writeFailed(error): return L("파일을 쓰지 못했어: ", "Couldn't write the file: ") + error.localizedDescription
            }
        }
    }

    /// 마지막 copyDrawings·saveSnapshot이 실패한 이유. 성공하면 nil.
    private(set) var lastSnapshotError: SnapshotError?

    func copyDrawings() {
        commitText()
        guard !items.isEmpty else { lastSnapshotError = .empty; showHint(L("복사할 그림이 없어", "Nothing to copy")); return NSSound.beep() }
        guard let result = render() else { lastSnapshotError = .renderFailed; return NSSound.beep() }
        lastSnapshotError = nil
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([result.image])
        NSSound(named: "Tink")?.play()
        showHint(L("그림을 클립보드에 복사했어", "Copied to clipboard"))
    }

    /// PNG를 모으는 폴더: 사진/ScreenInk. App Store 샌드박스에서도 사진 폴더 권한 하나로 쓸 수 있는 자리다.
    /// 샌드박스 안에서는 사진 폴더가 컨테이너 속 바로가기로 잡혀서, Finder에 진짜 경로가 보이게 풀어 둔다.
    static var saveFolder: URL {
        if let override = saveFolderOverride { return override }
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].resolvingSymlinksInPath()
        return pictures.appendingPathComponent("ScreenInk", isDirectory: true)
    }

    /// 테스트에서 사용자 사진 폴더 대신 쓸 폴더.
    static var saveFolderOverride: URL?

    @discardableResult
    func saveSnapshot() -> URL? {
        commitText()
        guard !items.isEmpty else {
            lastSnapshotError = .empty
            NSSound.beep()
            return nil
        }
        guard let result = render() else {
            lastSnapshotError = .renderFailed
            NSSound.beep()
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let folder = CanvasView.saveFolder
        var url = folder.appendingPathComponent("ScreenInk \(formatter.string(from: Date())).png")
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("ScreenInk \(formatter.string(from: Date())) \(suffix).png")
            suffix += 1
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try result.png.write(to: url)
            lastSnapshotError = nil
            NSSound(named: "Pop")?.play()
            return url
        } catch {
            lastSnapshotError = .writeFailed(error)
            NSLog("ScreenInk: snapshot save failed: %@", error.localizedDescription)
            NSSound.beep()
            return nil
        }
    }

    // MARK: - 테스트용

    /// 시연·README 스크린샷용: 그림을 통째로 바꾼다. 실행 취소 기록은 건드리지 않는다.
    func replaceItems(_ newItems: [Item]) {
        items = newItems
        needsDisplay = true
    }

    func loadDemo() {
        let w = bounds.width, h = bounds.height
        var wave: [CGPoint] = []
        for i in 0...120 {
            let x = w * 0.15 + CGFloat(i) * 3
            wave.append(CGPoint(x: x, y: h * 0.7 + sin(CGFloat(i) / 10) * 30))
        }
        items = [
            Item(shape: .stroke(points: wave, pressures: Array(repeating: 1, count: wave.count), arrow: true),
                 color: settings.palette[0], width: 5),
            Item(shape: .line(from: CGPoint(x: w * 0.2, y: h * 0.45), to: CGPoint(x: w * 0.4, y: h * 0.55), arrow: true),
                 color: settings.palette[4], width: 4),
            Item(shape: .rect(CGRect(x: w * 0.45, y: h * 0.4, width: 220, height: 140)), color: settings.palette[3], width: 4),
            Item(shape: .ellipse(CGRect(x: w * 0.65, y: h * 0.4, width: 200, height: 140)), color: settings.palette[2], width: 4),
            Item(shape: .text(L("ScreenInk 테스트", "ScreenInk demo"), origin: CGPoint(x: w * 0.2, y: h * 0.3), size: 32), color: settings.palette[5], width: 4),
            Item(shape: .badge(1, center: CGPoint(x: w * 0.47, y: h * 0.62)), color: settings.palette[1], width: 4),
        ]
        needsDisplay = true
    }
}
