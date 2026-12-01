import AppKit

@MainActor
protocol CanvasHost: AnyObject {
    func exitDrawing()
    func canvasWantsKey(_ canvas: CanvasView)
    func toggleSettingsFromPanel()
    func clearAllScreens()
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
    /// 단축키로 무언가 바꿨을 때 커서 옆에 잠깐 띄우는 한 줄.
    private var hintText: String?
    private var hintUntil: TimeInterval = 0

    /// 창 좌표의 마우스 위치. 이 화면 밖이면 nil. AppController의 타이머가 갱신한다.
    /// 헤일로처럼 커서만 따라다니는 장식이면 옛 자리와 새 자리만 다시 그린다. 화면 전체를 60Hz로 다시 그리지 않으려고.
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

    /// 그림을 보여 주는 상태(그리기 모드 또는 고스트 모드). false면 헤일로만 그린다.
    var showsDrawings = true {
        didSet { if showsDrawings != oldValue { needsDisplay = true } }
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
        // 그리기·고스트가 다 꺼져 있고 헤일로만 켜져 있으면 헤일로 하나만 그린다(클릭은 전부 통과).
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
        if settings.halo { drawHalo(at: m) }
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
        drawLabel("\(Int(settings.width.rounded()))pt", at: CGPoint(x: m.x + d / 2 + 8, y: m.y - 9), size: 11)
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

    private func drawHalo(at m: CGPoint) {
        let r = CanvasView.haloRadius
        NSColor.systemYellow.withAlphaComponent(0.35).setFill()
        NSBezierPath(ovalIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)).fill()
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
    /// 레이저 획 하나. 점마다 그린 시각에 따라 흐려지고 가늘어지며, 그라데이션이면 점마다 색이 이어서 바뀐다.
    ///
    /// 점 사이 짧은 구간을 하나씩 긋되, 투명 레이어 안에서 덮어쓰기(copy)로 그린다.
    /// 구간마다 앞 구간까지 한 칸 겹쳐 긋고 끝은 평평하게 둔다. 겹친 자리는 새 구간이 덮으니 진해지지 않고,
    /// 평평한 끝이 이미 칠해진 곳 안에 떨어져서 틈(머리카락 같은 선)도, 둥근 끝의 비늘 무늬도 안 생긴다.
    /// 색·진하기는 구간마다 조금씩만 달라서 이어 붙인 티가 안 난다. 둥근 끝은 획의 처음과 끝에만 찍는다.
    /// 화면에 남은(아직 다 안 사라진) 점만 그리므로 구간 수는 많아야 백 개 남짓이다.
    private func drawFadingStroke(_ item: Item, times: [TimeInterval], look: LaserLook, now: TimeInterval) {
        guard case let .stroke(points, pressures, arrow) = item.shape, points.count == times.count,
              !points.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let gradient = look.gradient
        let uniformPressure = pressures.allSatisfy { $0 == 1 }
        let alphas = times.map { fadeAlpha(finishedAt: $0, now: now) }
        guard let firstVisible = alphas.firstIndex(where: { $0 > 0 }) else { return }

        var distance = [CGFloat](repeating: 0, count: points.count)
        for i in points.indices.dropFirst() {
            distance[i] = distance[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        func color(at d: CGFloat) -> NSColor {
            gradient.isSolid ? item.color : gradient.color(at: d / LaserGradient.period, fallback: item.color)
        }
        func width(_ alpha: CGFloat, _ pressure: CGFloat) -> CGFloat {
            let base = uniformPressure ? item.width : item.width * (0.2 + 0.8 * pressure)
            return max(0.5, base * (0.35 + 0.65 * alpha))
        }

        // 곡선을 1.5pt 간격으로 촘촘히 짚어서 색·진하기·굵기를 짚은 점마다 보간한다.
        // 마우스 점 사이가 벌어져도 색이 계단처럼 바뀌지 않는다.
        // 한 가지 색이면 진하기·굵기만 천천히 바뀌니 조금 성기게 짚어도 된다.
        let sampleSpacing: CGFloat = gradient.isSolid ? 3 : 1.5
        struct Sample { let point: CGPoint; let alpha: CGFloat; let pressure: CGFloat; let distance: CGFloat }
        var samples: [Sample] = []
        let startIndex = max(0, firstVisible - 1)
        samples.append(Sample(point: points[startIndex], alpha: alphas[startIndex], pressure: pressures[startIndex],
                              distance: distance[startIndex]))
        if points.count > 1 {
            for i in (startIndex + 1)..<points.count {
                let a = points[i - 1], b = points[i]
                let (c1, c2) = Item.curveControls(points, to: i)
                let steps = max(1, Int((distance[i] - distance[i - 1]) / sampleSpacing))
                for k in 1...steps {
                    let u = CGFloat(k) / CGFloat(steps), v = 1 - u
                    let point = CGPoint(
                        x: v * v * v * a.x + 3 * v * v * u * c1.x + 3 * v * u * u * c2.x + u * u * u * b.x,
                        y: v * v * v * a.y + 3 * v * v * u * c1.y + 3 * v * u * u * c2.y + u * u * u * b.y)
                    samples.append(Sample(point: point, alpha: alphas[i - 1] + (alphas[i] - alphas[i - 1]) * u,
                                          pressure: pressures[i - 1] + (pressures[i] - pressures[i - 1]) * u,
                                          distance: distance[i - 1] + (distance[i] - distance[i - 1]) * u))
                }
            }
        }

        // 조각 n은 samples[n-1] → samples[n]. 바로 앞 조각까지 겹쳐 그어 평평한 끝이 칠해진 곳 안에 떨어지게 한다.
        struct Piece { let path: CGPath?; let dot: CGPoint; let width: CGFloat; let color: NSColor; let alpha: CGFloat }
        var pieces: [Piece] = []
        func dot(_ sample: Sample, like piece: Piece) -> Piece {
            Piece(path: nil, dot: sample.point, width: piece.width, color: piece.color, alpha: piece.alpha)
        }
        if samples.count == 1 {
            let only = samples[0]
            if only.alpha > 0 {
                pieces.append(Piece(path: nil, dot: only.point, width: width(only.alpha, only.pressure),
                                    color: color(at: 0), alpha: only.alpha))
            }
        } else {
            var previousDrawn = false
            for n in 1..<samples.count {
                let a = samples[n - 1], b = samples[n]
                let alpha = (a.alpha + b.alpha) / 2
                guard alpha > 0 else { previousDrawn = false; continue }
                let path = CGMutablePath()
                path.move(to: previousDrawn && n >= 2 ? samples[n - 2].point : a.point)
                if previousDrawn, n >= 2 { path.addLine(to: a.point) }
                path.addLine(to: b.point)
                pieces.append(Piece(path: path, dot: b.point, width: width(alpha, (a.pressure + b.pressure) / 2),
                                    color: color(at: (a.distance + b.distance) / 2), alpha: alpha))
                previousDrawn = true
            }
            // 획의 처음(아직 안 사라졌으면)과 끝만 둥글게. 처음 점은 조각보다 먼저, 끝 점은 나중에 찍는다.
            if let first = pieces.first, firstVisible == 0 { pieces.insert(dot(samples[0], like: first), at: 0) }
            if let last = pieces.last, let end = samples.last { pieces.append(dot(end, like: last)) }
        }
        guard !pieces.isEmpty else { return }

        let reach = item.width * (look.glow ? 3 : 1.5) + 4
        let visible = points[max(0, firstVisible - 1)...]
        let xs = visible.map(\.x), ys = visible.map(\.y)
        let bounds = CGRect(x: xs.min()! - reach, y: ys.min()! - reach,
                            width: xs.max()! - xs.min()! + reach * 2, height: ys.max()! - ys.min()! + reach * 2)

        func pass(widthScale: CGFloat, extra: CGFloat = 0, paint: (Piece) -> NSColor) {
            ctx.saveGState()
            ctx.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
            ctx.setBlendMode(.copy)
            ctx.setLineCap(.butt)
            ctx.setLineJoin(.round)
            for piece in pieces {
                let c = paint(piece).cgColor
                let w = piece.width * widthScale + extra
                if let path = piece.path {
                    ctx.addPath(path)
                    ctx.setLineWidth(w)
                    ctx.setStrokeColor(c)
                    ctx.strokePath()
                } else {
                    ctx.setFillColor(c)
                    ctx.fillEllipse(in: CGRect(x: piece.dot.x - w / 2, y: piece.dot.y - w / 2, width: w, height: w))
                }
            }
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        func tinted(_ color: NSColor, _ alpha: CGFloat) -> NSColor {
            color.withAlphaComponent(color.alphaComponent * alpha * look.opacity)
        }

        // 네온: 넓고 옅은 번짐 → 본 획 → 가운데 흰 심지.
        if look.glow { pass(widthScale: 2.8) { tinted($0.color, $0.alpha * 0.28) } }
        // 흑백: 본 획 아래에 그 자리 색과 반대 밝기의 테두리를 깐다.
        if gradient.invertedEdge { pass(widthScale: 1, extra: 3) { tinted(LaserGradient.inverted($0.color), $0.alpha) } }
        pass(widthScale: 1) { tinted($0.color, $0.alpha) }
        if look.glow { pass(widthScale: 0.3) { tinted(.white, $0.alpha * 0.7) } }

        if arrow, let headAlpha = alphas.last, headAlpha > 0 {
            let c = tinted(color(at: distance[points.count - 1]), headAlpha)
            c.setFill()
            c.setStroke()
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
        case .halo:
            settings.halo.toggle()
            showHint(settings.halo ? "커서 헤일로 켬" : "커서 헤일로 끔")
        case .laserGlow:
            settings.laserGlow.toggle()
            showHint(settings.laserGlow ? "레이저 네온 글로우 켬" : "레이저 네온 글로우 끔")
        case .laserColor:
            let all = LaserGradient.all
            let next = all[((all.firstIndex { $0.id == settings.laserGradient } ?? 0) + 1) % all.count]
            settings.laserGradient = next.id
            showHint("레이저 색: \(next.name)")
        case .laserEffect:
            let all = LaserEffect.allCases
            let next = all[((all.firstIndex(of: settings.laserEffect) ?? 0) + 1) % all.count]
            settings.laserEffect = next
            showHint("레이저 효과: \(next.title)")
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

    /// 누르고 있던 손짓을 버린다. 실행 취소·지우기로 그림 배열이 바뀌면 들고 있던 번호나 그리던 획이 어긋난다.
    private func cancelGesture() {
        current = nil
        currentTimes = []
        handIndex = nil
        erasing = false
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
            Item(shape: .text("ScreenInk 테스트", origin: CGPoint(x: w * 0.2, y: h * 0.3), size: 32), color: settings.palette[5], width: 4),
            Item(shape: .badge(1, center: CGPoint(x: w * 0.47, y: h * 0.62)), color: settings.palette[1], width: 4),
        ]
        needsDisplay = true
    }
}
