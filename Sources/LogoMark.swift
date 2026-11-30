import AppKit

/// 로고 마크: 화면 위에 휙 그은 붓 획 끝에 화살촉이 달린 모양.
/// 앱 아이콘(tools/icon)과 메뉴 막대 아이콘이 같은 정의를 쓴다. 좌표는 rect 안의 0...1 비율이다.
enum LogoMark {
    static let lineWidthRatio: CGFloat = 0.095

    private static let start = CGPoint(x: 0.17, y: 0.30)
    private static let c1 = CGPoint(x: 0.20, y: 0.68)
    private static let c2 = CGPoint(x: 0.44, y: 0.70)
    private static let mid = CGPoint(x: 0.47, y: 0.47)
    private static let c3 = CGPoint(x: 0.50, y: 0.26)
    private static let c4 = CGPoint(x: 0.62, y: 0.40)
    private static let end = CGPoint(x: 0.70, y: 0.60)

    private static func map(_ p: CGPoint, _ r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height)
    }

    /// 화살촉 뒤에서 끝나는 획.
    static func stroke(in r: CGRect) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: map(start, r))
        path.curve(to: map(mid, r), controlPoint1: map(c1, r), controlPoint2: map(c2, r))
        path.curve(to: map(end, r), controlPoint1: map(c3, r), controlPoint2: map(c4, r))
        path.lineWidth = r.width * lineWidthRatio
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    /// 획 끝 방향으로 뻗은 화살촉(채우기용).
    static func arrowHead(in r: CGRect) -> NSBezierPath {
        let e = map(end, r)
        let k = map(c4, r)
        let length = hypot(e.x - k.x, e.y - k.y)
        let d = CGPoint(x: (e.x - k.x) / length, y: (e.y - k.y) / length)
        let n = CGPoint(x: -d.y, y: d.x)
        let size = r.width
        let tip = CGPoint(x: e.x + d.x * size * 0.12, y: e.y + d.y * size * 0.12)
        let back = CGPoint(x: e.x - d.x * size * 0.035, y: e.y - d.y * size * 0.035)
        let half = size * 0.095
        let path = NSBezierPath()
        path.move(to: tip)
        path.line(to: CGPoint(x: back.x + n.x * half, y: back.y + n.y * half))
        path.line(to: CGPoint(x: back.x - n.x * half, y: back.y - n.y * half))
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = size * 0.03
        return path
    }

    static func draw(in r: CGRect, color: NSColor) {
        color.setStroke()
        color.setFill()
        stroke(in: r).stroke()
        let head = arrowHead(in: r)
        head.fill()
        head.stroke()
    }

    /// 메뉴 막대용 템플릿 이미지. active면 둥근 사각형 안에 마크를 뚫어 그린다.
    static func statusImage(active: Bool, ghost: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            let box = bounds.insetBy(dx: 0.5, dy: 0.5)
            if active {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: box, xRadius: 4.5, yRadius: 4.5).fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                draw(in: CGRect(x: -1, y: -1.5, width: 20, height: 20), color: .black)
                NSGraphicsContext.current?.compositingOperation = .sourceOver
            } else {
                // 마크가 단위 사각형의 가운데 2/3쯤만 쓰므로, 18pt 칸을 채우도록 넓은 상자에 그린다.
                draw(in: CGRect(x: -3, y: -3.5, width: 24, height: 24), color: .black)
                if ghost {
                    // 고스트 모드: 그림이 화면에 남아 있다는 표시로 오른쪽 아래 점.
                    NSBezierPath(ovalIn: CGRect(x: bounds.maxX - 5, y: bounds.minY, width: 5, height: 5)).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
