import AppKit

/// 화면에 남는 그림 하나. 값 타입이라 실행 취소 스택에 배열째 복사해 둔다.
struct Item {
    enum Shape {
        case stroke(points: [CGPoint], pressures: [CGFloat], arrow: Bool)
        /// 형광펜: 넓고 반투명한 한 줄. 한 경로로 칠해서 획이 스스로 겹쳐도 진해지지 않는다.
        case highlight(points: [CGPoint])
        case line(from: CGPoint, to: CGPoint, arrow: Bool)
        case rect(CGRect)
        case roundedRect(CGRect)
        case ellipse(CGRect)
        case text(String, origin: CGPoint, size: CGFloat)
        case badge(Int, center: CGPoint)
    }

    var shape: Shape
    var color: NSColor
    var width: CGFloat
    /// 사각형·원의 속 채우기. 다른 모양은 무시한다.
    var fill: ShapeFill = .none

    /// 형광펜 너비: 펜 굵기의 약 세 배.
    static func highlightWidth(_ penWidth: CGFloat) -> CGFloat { min(max(12, penWidth * 3 + 6), 90) }

    /// 형광펜 색: 불투명한 색은 40%로 낮추고, 이미 반투명한 색(형광펜 팔레트)은 그대로 쓴다.
    static func highlightColor(_ color: NSColor) -> NSColor {
        color.alphaComponent > 0.95 ? color.withAlphaComponent(0.4) : color
    }

    static func cornerRadius(_ r: CGRect, width: CGFloat) -> CGFloat {
        min(min(r.width, r.height) * 0.22, 22 + width)
    }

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
        case let .highlight(points):
            Item.highlightColor(color).setStroke()
            let path = Item.smoothPath(points)
            path.lineWidth = width
            path.lineCapStyle = .square
            path.lineJoinStyle = .round
            path.stroke()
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
            drawClosed(NSBezierPath(rect: r))
        case let .roundedRect(r):
            let radius = Item.cornerRadius(r, width: width)
            drawClosed(NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius))
        case let .ellipse(r):
            drawClosed(NSBezierPath(ovalIn: r))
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

    private func drawClosed(_ path: NSBezierPath) {
        switch fill {
        case .none: break
        case .soft:
            color.withAlphaComponent(color.alphaComponent * 0.22).setFill()
            path.fill()
        case .solid:
            path.fill()
        }
        Item.style(path, width)
        path.stroke()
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

    /// points[i-1] → points[i] 구간을 곡선으로 잇는 3차 베지어 제어점 두 개.
    /// 구심(centripetal) Catmull-Rom이라 모든 점을 지나고, 점 간격이 고르지 않아도 고리나 튀어나옴이 없다.
    /// 앞뒤 구간과 접선이 이어져서 구간을 나눠 그려도 꺾이지 않는다.
    static func curveControls(_ points: [CGPoint], to i: Int) -> (CGPoint, CGPoint) {
        let p1 = points[i - 1], p2 = points[i]
        let p0 = i >= 2 ? points[i - 2] : p1
        let p3 = i + 1 < points.count ? points[i + 1] : p2
        func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { sqrt(hypot(b.x - a.x, b.y - a.y)) }
        let d1 = dist(p0, p1), d2 = dist(p1, p2), d3 = dist(p2, p3)
        guard d2 > 1e-4 else { return (p1, p2) }
        func blend(_ a: CGPoint, _ wa: CGFloat, _ b: CGPoint, _ wb: CGFloat, _ c: CGPoint, _ wc: CGFloat, _ div: CGFloat) -> CGPoint {
            CGPoint(x: (a.x * wa + b.x * wb + c.x * wc) / div, y: (a.y * wa + b.y * wb + c.y * wc) / div)
        }
        let c1 = d1 < 1e-4 ? p1 : blend(p2, d1 * d1, p0, -d2 * d2, p1, 2 * d1 * d1 + 3 * d1 * d2 + d2 * d2, 3 * d1 * (d1 + d2))
        let c2 = d3 < 1e-4 ? p2 : blend(p1, d3 * d3, p3, -d2 * d2, p2, 2 * d3 * d3 + 3 * d3 * d2 + d2 * d2, 3 * d3 * (d3 + d2))
        return (c1, c2)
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
        case let .stroke(points, _, _), let .highlight(points):
            return Item.smoothPath(points).cgPath
        case let .line(a, b, _):
            let path = CGMutablePath()
            path.move(to: a)
            path.addLine(to: b)
            return path
        case let .rect(r):
            return CGPath(rect: r, transform: nil)
        case let .roundedRect(r):
            let radius = min(Item.cornerRadius(r, width: width), r.width / 2, r.height / 2)
            return CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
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
        if fill != .none, outline.contains(point) { return true }
        return outline
            .copy(strokingWithWidth: width + tolerance * 2, lineCap: .round, lineJoin: .round, miterLimit: 10)
            .contains(point)
    }

    mutating func offset(dx: CGFloat, dy: CGFloat) {
        func move(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + dx, y: p.y + dy) }
        switch shape {
        case let .stroke(points, pressures, arrow):
            shape = .stroke(points: points.map(move), pressures: pressures, arrow: arrow)
        case let .highlight(points):
            shape = .highlight(points: points.map(move))
        case let .line(a, b, arrow):
            shape = .line(from: move(a), to: move(b), arrow: arrow)
        case let .rect(r):
            shape = .rect(r.offsetBy(dx: dx, dy: dy))
        case let .roundedRect(r):
            shape = .roundedRect(r.offsetBy(dx: dx, dy: dy))
        case let .ellipse(r):
            shape = .ellipse(r.offsetBy(dx: dx, dy: dy))
        case let .text(string, origin, size):
            shape = .text(string, origin: move(origin), size: size)
        case let .badge(number, center):
            shape = .badge(number, center: move(center))
        }
    }
}
