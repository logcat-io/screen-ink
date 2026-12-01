import AppKit

@MainActor
protocol CanvasHost: AnyObject {
    func exitDrawing()
    func canvasWantsKey(_ canvas: CanvasView)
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
    private var shiftTap = false
    private var exporting = false
    private var editor: NSTextField?
    /// −/+로 굵기를 바꾼 직후 커서에 크기 미리보기를 띄울 마감 시각.
    private var sizeHintUntil: TimeInterval = 0
    private var sizeHintVisible = false

    /// 창 좌표의 마우스 위치. 이 화면 밖이면 nil. AppController의 타이머가 갱신한다.
    var mouse: CGPoint? {
        didSet { if mouse != oldValue, needsPointerRedraw { needsDisplay = true } }
    }

    /// 입력을 받는 상태(그리기 모드 또는 고스트 모드에서 fn을 누른 동안).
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

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        guard drawingActive else { return }
        switch settings.tool {
        case .text: addCursorRect(bounds, cursor: .iBeam)
        case .hand: addCursorRect(bounds, cursor: .openHand)
        default: addCursorRect(bounds, cursor: .crosshair)
        }
    }

    // MARK: - 그리기

    override func draw(_ dirtyRect: NSRect) {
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
        drawPointerDecorations()
    }

    private func drawPointerDecorations() {
        guard let m = mouse else {
            if settings.flashlight {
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
        if settings.halo {
            let r: CGFloat = 28
            NSColor.systemYellow.withAlphaComponent(0.35).setFill()
            NSBezierPath(ovalIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)).fill()
        }
        if settings.flashlight {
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
        let d = max(settings.width, 2)
        let dot = CGRect(x: m.x - d / 2, y: m.y - d / 2, width: d, height: d)
        settings.color.setFill()
        NSBezierPath(ovalIn: dot).fill()
        let ring = NSBezierPath(ovalIn: dot.insetBy(dx: -3, dy: -3))
        NSColor(white: 1, alpha: 0.9).setStroke()
        ring.lineWidth = 1.5
        ring.stroke()
        let label = "\(Int(settings.width.rounded()))pt" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attrs)
        let box = CGRect(x: m.x + d / 2 + 8, y: m.y - size.height / 2 - 2, width: size.width + 10, height: size.height + 4)
        NSColor(white: 0.1, alpha: 0.8).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        label.draw(at: CGPoint(x: box.minX + 5, y: box.minY + 2), withAttributes: attrs)
    }

    // MARK: - 마우스·펜

    private func pressure(_ event: NSEvent) -> CGFloat {
        event.subtype == .tabletPoint ? max(0.05, CGFloat(event.pressure)) : 1
    }

    override func tabletProximity(with event: NSEvent) {
        penEraserEnd = event.isEnteringProximity && event.pointingDeviceType == .eraser
    }

    override func mouseDown(with event: NSEvent) {
        shiftTap = false
        if window?.isKeyWindow == false { host?.canvasWantsKey(self) }
        if editor != nil {
            commitText()
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        let mods = event.modifierFlags
        if settings.tool == .eraser || penEraserEnd || (mods.contains(.control) && mods.contains(.option)) {
            erasing = true
            erasedThisGesture = false
            erase(at: p)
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
        case .line, .arrow, .rect, .ellipse:
            current = shapeItem(from: p, to: p, constrain: false)
        case .text:
            beginText(at: p)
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
        case .line, .arrow, .rect, .ellipse:
            current = shapeItem(from: dragStart, to: p, constrain: event.modifierFlags.contains(.shift))
        case .hand:
            guard let i = handIndex else { return }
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
        case let .rect(r), let .ellipse(r):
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
    /// 레이저 획 하나. 점마다 그린 시각에 따라 흐려지고 가늘어진다.
    /// 진하기(16단계)와 그라데이션 칸(한 바퀴 48칸)이 같은 점끼리 한 경로로 묶어 그린다.
    /// 경로 사이 이음매는 평평하게 두고(겹친 자리가 진해지지 않게) 획 양 끝만 둥글게 찍는다.
    private func drawFadingStroke(_ item: Item, times: [TimeInterval], look: LaserLook, now: TimeInterval) {
        guard case let .stroke(points, pressures, arrow) = item.shape, points.count == times.count,
              let firstPoint = points.first else { return }
        let gradient = look.gradient
        let opacity = look.opacity
        let glow = look.glow
        let steps: CGFloat = 16
        let colorSteps: CGFloat = 48
        func level(_ index: Int) -> CGFloat {
            (fadeAlpha(finishedAt: times[index], now: now) * steps).rounded(.up) / steps
        }
        var distance = [CGFloat](repeating: 0, count: points.count)
        for i in points.indices.dropFirst() {
            distance[i] = distance[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        func bucket(_ index: Int) -> Int {
            gradient.isSolid ? 0 : Int(distance[index] / LaserGradient.period * colorSteps)
        }
        func base(_ bucket: Int) -> NSColor {
            gradient.isSolid ? item.color : gradient.color(at: (CGFloat(bucket) + 0.5) / colorSteps, fallback: item.color)
        }
        func paint(_ color: NSColor, _ alpha: CGFloat) -> NSColor {
            color.withAlphaComponent(color.alphaComponent * alpha * opacity)
        }
        func width(_ alpha: CGFloat, _ pressure: CGFloat) -> CGFloat {
            let base = pressures.allSatisfy({ $0 == 1 }) ? item.width : item.width * (0.2 + 0.8 * pressure)
            return max(0.5, base * (0.35 + 0.65 * alpha))
        }
        func dot(_ p: CGPoint, _ w: CGFloat) {
            NSBezierPath(ovalIn: CGRect(x: p.x - w / 2, y: p.y - w / 2, width: w, height: w)).fill()
        }

        struct Run { let path: NSBezierPath; let width: CGFloat; let color: NSColor; let alpha: CGFloat; let ends: [CGPoint] }
        var runs: [Run] = []
        if points.count == 1 {
            let alpha = level(0)
            guard alpha > 0 else { return }
            let path = NSBezierPath()
            path.move(to: firstPoint)
            runs.append(Run(path: path, width: width(alpha, pressures[0]), color: base(0), alpha: alpha, ends: [firstPoint]))
        }
        var start = 0
        while start < points.count - 1 {
            let alpha = level(start + 1), colorBucket = bucket(start + 1)
            var end = start + 1
            while end + 1 < points.count, level(end + 1) == alpha, bucket(end + 1) == colorBucket { end += 1 }
            if alpha > 0 {
                let path = NSBezierPath()
                path.move(to: points[start])
                for i in (start + 1)...end {
                    let (c1, c2) = Item.curveControls(points, to: i)
                    path.curve(to: points[i], controlPoint1: c1, controlPoint2: c2)
                }
                Item.style(path, 1)
                path.lineCapStyle = .butt
                let pressure = pressures[start...end].reduce(0, +) / CGFloat(end - start + 1)
                let ends = [start, end].filter { $0 == 0 || $0 == points.count - 1 }.map { points[$0] }
                runs.append(Run(path: path, width: width(alpha, pressure), color: base(colorBucket), alpha: alpha, ends: ends))
            }
            start = end
        }

        // 네온: 넓고 옅은 번짐 → 본 획 → 가운데 흰 심지 순서로 겹친다.
        var passes: [(scale: CGFloat, color: (Run) -> NSColor)] = []
        if glow { passes.append((2.8, { paint($0.color, $0.alpha * 0.28) })) }
        passes.append((1, { paint($0.color, $0.alpha) }))
        if glow { passes.append((0.3, { paint(.white, $0.alpha * 0.7) })) }
        for pass in passes {
            for run in runs {
                let color = pass.color(run)
                let w = run.width * pass.scale
                if !run.path.isEmpty, run.path.elementCount > 1 {
                    run.path.lineWidth = w
                    color.setStroke()
                    run.path.stroke()
                }
                color.setFill()
                for p in run.ends { dot(p, w) }
            }
        }

        let headAlpha = level(points.count - 1)
        if arrow, headAlpha > 0 {
            let color = paint(base(bucket(points.count - 1)), headAlpha)
            color.setFill()
            color.setStroke()
            Item.drawArrowHead(from: Item.point(in: points, before: max(12, item.width * 3)),
                               to: points[points.count - 1], width: item.width)
        }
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
        let spacing: CGFloat = effect == .snow ? 14 : effect == .stars ? 12 : 9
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

    override func scrollWheel(with event: NSEvent) {
        let step = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.1 : 1)
        guard step != 0 else { return }
        if settings.flashlight {
            settings.flashlightRadius = (settings.flashlightRadius + step * 4).clamped(30, 800)
        } else if settings.tool == .eraser {
            settings.eraserRadius = (settings.eraserRadius + step).clamped(4, 150)
        } else {
            settings.width = (settings.width + step * 0.5).clamped(1, 40)
            current?.width = settings.width
        }
    }

    /// −/+ 한 번. 그리는 중인 획·도형에도 바로 반영하고, 커서에 새 크기를 잠깐 보여 준다.
    /// 굵을수록 한 칸을 크게 잡아서 1→40을 너무 오래 누르지 않게 한다(오르내림이 서로 되돌아가게 맞춤).
    func adjustSize(_ direction: CGFloat) {
        if settings.flashlight {
            settings.flashlightRadius = (settings.flashlightRadius + direction * 20).clamped(30, 800)
        } else if settings.tool == .eraser {
            settings.eraserRadius = (settings.eraserRadius + direction * 2).clamped(4, 150)
        } else {
            let w = settings.width.rounded()
            let step: CGFloat = direction > 0 ? (w < 10 ? 1 : w < 20 ? 2 : 4) : (w <= 10 ? 1 : w <= 20 ? 2 : 4)
            settings.width = (w + direction * step).clamped(1, 40)
            current?.width = settings.width
        }
        sizeHintUntil = ProcessInfo.processInfo.systemUptime + 0.8
        sizeHintVisible = true
        needsDisplay = true
    }

    private func shapeItem(from a: CGPoint, to target: CGPoint, constrain: Bool) -> Item {
        var b = target
        let tool = settings.tool
        if constrain {
            if tool == .line || tool == .arrow {
                let step: CGFloat = .pi / 4
                let angle = (atan2(b.y - a.y, b.x - a.x) / step).rounded() * step
                let length = hypot(b.x - a.x, b.y - a.y)
                b = CGPoint(x: a.x + length * cos(angle), y: a.y + length * sin(angle))
            } else {
                let side = max(abs(b.x - a.x), abs(b.y - a.y))
                b = CGPoint(x: a.x + (b.x >= a.x ? side : -side), y: a.y + (b.y >= a.y ? side : -side))
            }
        }
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        let shape: Item.Shape
        switch tool {
        case .line: shape = .line(from: a, to: b, arrow: false)
        case .arrow: shape = .line(from: a, to: b, arrow: true)
        case .rect: shape = .rect(rect)
        default: shape = .ellipse(rect)
        }
        return Item(shape: shape, color: settings.color, width: settings.width)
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

    private static let digitKeys: [UInt16: Int] = [
        18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9, 29: 0,
    ]

    /// − / + 키(=, ⇧=, 키패드 포함)는 단축키 설정과 상관없이 늘 굵기를 바꾼다. 단축키에 걸어 둔 키가 먼저다.
    private static let sizeKeys: [UInt16: CGFloat] = [27: -1, 24: 1, 78: -1, 69: 1]

    override func keyDown(with event: NSEvent) {
        shiftTap = false
        if let action = Shortcuts.shared.action(for: event) {
            perform(action)
            return
        }
        let mods = event.modifierFlags.intersection(KeyCombo.relevant)
        if let direction = CanvasView.sizeKeys[event.keyCode], mods.subtracting(.shift).isEmpty {
            adjustSize(direction)
            return
        }
        if mods == .control, let n = CanvasView.digitKeys[event.keyCode] {
            addBadge(n == 0 ? 10 : n)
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
        case .pickColor: ColorEditor.shared.edit(slot: settings.colorIndex)
        case .widthDown: adjustSize(-1)
        case .widthUp: adjustSize(1)
        case .whiteboard: settings.whiteboard.toggle()
        case .undo: undo()
        case .redo: redo()
        case .clear: clearAll()
        case .copy: copyDrawings()
        case .save: saveSnapshot()
        case .exit: host?.exitDrawing()
        default: break
        }
    }

    /// Shift만 눌렀다 떼면 손전등을 켜고 끈다. 중간에 다른 키·클릭이 끼면 취소한다.
    override func flagsChanged(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        if mods == .shift {
            shiftTap = true
        } else if mods.isEmpty, shiftTap {
            shiftTap = false
            settings.flashlight.toggle()
        } else {
            shiftTap = false
        }
    }

    private func addBadge(_ number: Int) {
        let center = mouse ?? CGPoint(x: bounds.midX, y: bounds.midY)
        add(Item(shape: .badge(number, center: center), color: settings.color, width: settings.width))
    }

    // MARK: - 실행 취소

    private func pushUndo() {
        undoStack.append(items)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return NSSound.beep() }
        redoStack.append(items)
        items = previous
        needsDisplay = true
    }

    func redo() {
        guard let next = redoStack.popLast() else { return NSSound.beep() }
        undoStack.append(items)
        items = next
        needsDisplay = true
    }

    func clearAll() {
        commitText()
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
    func copyDrawings() {
        guard !items.isEmpty, let result = render() else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([result.image])
        NSSound(named: "Tink")?.play()
    }

    @discardableResult
    func saveSnapshot() -> URL? {
        guard !items.isEmpty, let result = render() else {
            NSSound.beep()
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        var url = desktop.appendingPathComponent("ScreenInk \(formatter.string(from: Date())).png")
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = desktop.appendingPathComponent("ScreenInk \(formatter.string(from: Date())) \(suffix).png")
            suffix += 1
        }
        do {
            try result.png.write(to: url)
            NSSound(named: "Pop")?.play()
            return url
        } catch {
            NSLog("ScreenInk: snapshot save failed: %@", error.localizedDescription)
            NSSound.beep()
            return nil
        }
    }

    // MARK: - 테스트용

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
            Item(shape: .text("ScreenInk 테스트", origin: CGPoint(x: w * 0.2, y: h * 0.3), size: 32), color: settings.palette[5], width: 4),
            Item(shape: .badge(1, center: CGPoint(x: w * 0.47, y: h * 0.62)), color: settings.palette[1], width: 4),
        ]
        needsDisplay = true
    }
}
