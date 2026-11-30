import AppKit

/// 화면에 남는 그림 하나. 값 타입이라 실행 취소 스택에 배열째 복사해 둔다.
struct Item {
    enum Shape {
        case stroke(points: [CGPoint], pressures: [CGFloat], arrow: Bool)
        case line(from: CGPoint, to: CGPoint, arrow: Bool)
        case rect(CGRect)
        case ellipse(CGRect)
        case text(String, origin: CGPoint, size: CGFloat)
        case badge(Int, center: CGPoint)
    }

    var shape: Shape
    var color: NSColor
    var width: CGFloat

    static func textAttributes(size: CGFloat, color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color]
    }

    static func headLength(_ width: CGFloat) -> CGFloat { max(14, width * 4) }

    var badgeDiameter: CGFloat { max(26, width * 4) }

    // MARK: - 그리기

    func draw() {
        color.setStroke()
        color.setFill()
        switch shape {
        case let .stroke(points, pressures, arrow):
            Item.drawStroke(points: points, pressures: pressures, width: width)
            if arrow, points.count > 1, let end = points.last {
                let from = Item.point(in: points, before: max(12, width * 3))
                Item.drawArrowHead(from: from, to: end, width: width)
            }
        case let .line(a, b, arrow):
            var end = b
            if arrow {
                // 둥근 선 끝이 화살촉 끝을 뚫고 나오지 않게 선을 조금 줄인다.
                let length = hypot(b.x - a.x, b.y - a.y)
                let head = Item.headLength(width)
                if length > head {
                    let t = (length - head * 0.6) / length
                    end = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                }
            }
            let path = NSBezierPath()
            path.move(to: a)
            path.line(to: end)
            Item.style(path, width)
            path.stroke()
            if arrow { Item.drawArrowHead(from: a, to: b, width: width) }
        case let .rect(r):
            let path = NSBezierPath(rect: r)
            Item.style(path, width)
            path.stroke()
        case let .ellipse(r):
            let path = NSBezierPath(ovalIn: r)
            Item.style(path, width)
            path.stroke()
        case let .text(string, origin, size):
            NSAttributedString(string: string, attributes: Item.textAttributes(size: size, color: color)).draw(at: origin)
        case let .badge(number, center):
            let d = badgeDiameter
            NSBezierPath(ovalIn: CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)).fill()
            let label = NSAttributedString(
                string: "\(number)",
                attributes: Item.textAttributes(size: d * 0.55, color: Item.isLight(color) ? .black : .white)
            )
            let size = label.size()
            label.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        }
    }

    static func style(_ path: NSBezierPath, _ width: CGFloat) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
    }

    static func isLight(_ color: NSColor) -> Bool {
        guard let c = color.usingColorSpace(.sRGB) else { return false }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.7
    }

    static func drawArrowHead(from a: CGPoint, to b: CGPoint, width: CGFloat) {
        let angle = atan2(b.y - a.y, b.x - a.x)
        let length = headLength(width)
        let spread: CGFloat = .pi / 7
        let path = NSBezierPath()
        path.move(to: b)
        path.line(to: CGPoint(x: b.x - length * cos(angle - spread), y: b.y - length * sin(angle - spread)))
        path.line(to: CGPoint(x: b.x - length * cos(angle + spread), y: b.y - length * sin(angle + spread)))
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = max(1, width * 0.5)
        path.fill()
        path.stroke()
    }

    /// 끝점에서 경로를 따라 distance만큼 거슬러 올라간 점. 화살촉 방향을 손떨림에 덜 민감하게 만든다.
    static func point(in points: [CGPoint], before distance: CGFloat) -> CGPoint {
        guard var previous = points.last else { return .zero }
        var travelled: CGFloat = 0
        for p in points.reversed().dropFirst() {
            travelled += hypot(previous.x - p.x, previous.y - p.y)
            if travelled >= distance { return p }
            previous = p
        }
        return points[0]
    }

    /// 중점을 잇는 2차 곡선으로 손그림을 부드럽게 만든다.
    static func smoothPath(_ points: [CGPoint]) -> NSBezierPath {
        let path = NSBezierPath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count < 3 {
            if points.count == 1 {
                path.line(to: CGPoint(x: first.x + 0.01, y: first.y))
            } else {
                path.line(to: points[1])
            }
            return path
        }
        for i in 1..<(points.count - 1) {
            let mid = CGPoint(x: (points[i].x + points[i + 1].x) / 2, y: (points[i].y + points[i + 1].y) / 2)
            path.curve(to: mid, controlPoint: points[i])
        }
        path.line(to: points[points.count - 1])
        return path
    }

    static func drawStroke(points: [CGPoint], pressures: [CGFloat], width: CGFloat) {
        guard let first = points.first else { return }
        if points.count == 1 {
            let w = max(1, width * (0.2 + 0.8 * (pressures.first ?? 1)))
            NSBezierPath(ovalIn: CGRect(x: first.x - w / 2, y: first.y - w / 2, width: w, height: w)).fill()
            return
        }
        if pressures.allSatisfy({ $0 == 1 }) {
            let path = smoothPath(points)
            style(path, width)
            path.stroke()
            return
        }
        // 펜 압력이 있으면 구간마다 굵기를 바꿔 그린다.
        for i in 1..<points.count {
            let pressure = (pressures[i - 1] + pressures[i]) / 2
            let path = NSBezierPath()
            path.move(to: points[i - 1])
            path.line(to: points[i])
            style(path, max(0.5, width * (0.2 + 0.8 * pressure)))
            path.stroke()
        }
    }

    // MARK: - 선택·지우기

    private var outline: CGPath? {
        switch shape {
        case let .stroke(points, _, _):
            return Item.smoothPath(points).cgPath
        case let .line(a, b, _):
            let path = CGMutablePath()
            path.move(to: a)
            path.addLine(to: b)
            return path
        case let .rect(r):
            return CGPath(rect: r, transform: nil)
        case let .ellipse(r):
            return CGPath(ellipseIn: r, transform: nil)
        case .text, .badge:
            return nil
        }
    }

    private var box: CGRect? {
        switch shape {
        case let .text(string, origin, size):
            return CGRect(origin: origin, size: NSAttributedString(string: string, attributes: Item.textAttributes(size: size, color: color)).size())
        case let .badge(_, center):
            let d = badgeDiameter
            return CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
        default:
            return nil
        }
    }

    func hit(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        if let box { return box.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
        guard let outline else { return false }
        return outline
            .copy(strokingWithWidth: width + tolerance * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)
            .contains(point)
    }

    mutating func offset(dx: CGFloat, dy: CGFloat) {
        func move(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        switch shape {
        case let .stroke(points, pressures, arrow):
            shape = .stroke(points: points.map(move), pressures: pressures, arrow: arrow)
        case let .line(a, b, arrow):
            shape = .line(from: move(a), to: move(b), arrow: arrow)
        case let .rect(r):
            shape = .rect(r.offsetBy(dx: dx, dy: dy))
        case let .ellipse(r):
            shape = .ellipse(r.offsetBy(dx: dx, dy: dy))
        case let .text(string, origin, size):
            shape = .text(string, origin: move(origin), size: size)
        case let .badge(number, center):
            shape = .badge(number, center: move(center))
        }
    }
}
