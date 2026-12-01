import AppKit

/// 레이저 색. "지금 색"이면 팔레트에서 고른 색 하나, 나머지는 획을 따라 흐르는 그라데이션이다.
struct LaserGradient {
    let id: String
    let name: String
    let hexes: [String]
    /// 켜면 본 획 둘레에 그 자리 색의 반대 밝기로 테두리를 두른다.
    /// 흑백처럼 흰색·검은색이 섞인 획이 흰 화면에서도, 검은 화면에서도 끊기지 않고 보이게 한다.
    var invertedEdge = false

    var colors: [NSColor] { hexes.compactMap(NSColor.init(hex:)) }
    var edgeColors: [NSColor] { colors.map(LaserGradient.inverted) }

    static func inverted(_ color: NSColor) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? .black
        return NSColor(srgbRed: 1 - c.redComponent, green: 1 - c.greenComponent, blue: 1 - c.blueComponent, alpha: c.alphaComponent)
    }
    var isSolid: Bool { hexes.isEmpty }

    /// 그라데이션 한 바퀴의 길이(pt). 이 거리를 그으면 색이 처음으로 돌아온다.
    static let period: CGFloat = 420

    static let solid = LaserGradient(id: "solid", name: "지금 색", hexes: [])
    static let all: [LaserGradient] = [
        solid,
        LaserGradient(id: "rainbow", name: "무지개", hexes: ["FF3B30", "FF9500", "FFD60A", "34C759", "0A84FF", "AF52DE"]),
        LaserGradient(id: "sunset", name: "노을", hexes: ["FF5E62", "FF9966", "FFC371", "FF7EB3"]),
        LaserGradient(id: "ocean", name: "바다", hexes: ["00C6FF", "0072FF", "6A5AF9", "00E0C6"]),
        LaserGradient(id: "aurora", name: "오로라", hexes: ["00F5A0", "00D9F5", "7B61FF", "E056FD"]),
        LaserGradient(id: "candy", name: "사탕", hexes: ["FF9A9E", "FECFEF", "A18CD1", "84FAB0"]),
        LaserGradient(id: "flame", name: "불꽃", hexes: ["FF1E00", "FF7A00", "FFD000", "FF4D00"]),
        LaserGradient(id: "mono", name: "흑백", hexes: ["111111", "FFFFFF"], invertedEdge: true),
        LaserGradient(id: "terminal", name: "터미널", hexes: ["00FF66", "00C853", "7CFFA4"]),
    ]

    static func find(_ id: String) -> LaserGradient {
        let id = id == "ink" ? "mono" : id  // 0.7.0의 "검은 선"은 흑백으로 합쳤다.
        return all.first { $0.id == id } ?? solid
    }

    /// t는 0...1 한 바퀴 위치. 마지막 색에서 첫 색으로 다시 이어져 끊김 없이 돈다.
    func color(at t: CGFloat, fallback: NSColor) -> NSColor {
        let list = colors.compactMap { $0.usingColorSpace(.sRGB) }
        guard list.count > 1 else { return list.first ?? fallback }
        var u = t.truncatingRemainder(dividingBy: 1)
        if u < 0 { u += 1 }
        let position = u * CGFloat(list.count)
        let i = Int(position) % list.count
        let f = position - CGFloat(Int(position))
        let a = list[i], b = list[(i + 1) % list.count]
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * f,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * f,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * f,
                       alpha: 1)
    }
}

/// 레이저 획 하나에 고정되는 꾸밈. 효과 입자는 뿌린 순간 색이 정해지므로 여기엔 없다.
struct LaserLook {
    let gradient: LaserGradient
    let opacity: CGFloat
    let glow: Bool

    @MainActor static var current: LaserLook {
        let s = Settings.shared
        return LaserLook(gradient: LaserGradient.find(s.laserGradient), opacity: CGFloat(s.laserOpacity), glow: s.laserGlow)
    }
}

/// 레이저를 그을 때 획에서 떨어지는 장식.
enum LaserEffect: String, CaseIterable {
    case none, stars, snow, sparkles, code, binary

    var title: String {
        switch self {
        case .none: return "없음"
        case .stars: return "별"
        case .snow: return "눈"
        case .sparkles: return "반짝이"
        case .code: return "코드"
        case .binary: return "0·1"
        }
    }

    /// 획을 따라 몇 pt마다 하나씩 뿌릴지.
    var spacing: CGFloat {
        switch self {
        case .snow: return 14
        case .stars: return 12
        case .sparkles: return 9
        case .code: return 18
        case .binary: return 11
        case .none: return .infinity
        }
    }

    /// 코드 효과에 쓰는 개발 기호.
    static let codeGlyphs = ["{}", "</>", "=>", "()", ";", "&&", "||", "!=", "==", "#", "$", "λ", "[]", "::",
                             "->", "0x", "fn", "if", "//", "++", "?:", "@", "%", "<>", "*", "~"]
}

/// 장식 입자 하나. 캔버스 좌표(y가 위로 증가)를 쓴다.
struct Particle {
    var position: CGPoint
    var velocity: CGVector
    let born: TimeInterval
    let life: TimeInterval
    let size: CGFloat
    let color: NSColor
    var angle: CGFloat
    let spin: CGFloat
    let phase: CGFloat
    let effect: LaserEffect
    /// 코드 효과는 기호 번호, 0·1 효과는 숫자가 바뀌는 순서를 정하는 씨앗.
    var seed: Int = 0

    /// 획 위 한 점에서 효과에 맞게 하나 만든다.
    static func make(_ effect: LaserEffect, at p: CGPoint, color: NSColor, width: CGFloat, now: TimeInterval) -> Particle {
        func r(in range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range) }
        switch effect {
        case .stars:
            return Particle(position: CGPoint(x: p.x + r(in: -4...4), y: p.y + r(in: -4...4)),
                            velocity: CGVector(dx: r(in: -60...60), dy: r(in: 10...90)),
                            born: now, life: Double(r(in: 0.9...1.5)), size: r(in: 5...10) + width * 0.3,
                            color: color, angle: r(in: 0...(2 * .pi)), spin: r(in: -5...5), phase: 0, effect: effect)
        case .snow:
            return Particle(position: CGPoint(x: p.x + r(in: -8...8), y: p.y + r(in: -6...6)),
                            velocity: CGVector(dx: r(in: -12...12), dy: r(in: -45 ... -20)),
                            born: now, life: Double(r(in: 1.8...2.8)), size: r(in: 3...7),
                            color: NSColor(srgbRed: 0.93, green: 0.97, blue: 1, alpha: 1),
                            angle: r(in: 0...(2 * .pi)), spin: r(in: -1.5...1.5), phase: r(in: 0...(2 * .pi)), effect: effect)
        case .sparkles:
            let a = r(in: 0...(2 * .pi)), speed = r(in: 10...40)
            return Particle(position: CGPoint(x: p.x + r(in: -6...6), y: p.y + r(in: -6...6)),
                            velocity: CGVector(dx: cos(a) * speed, dy: sin(a) * speed),
                            born: now, life: Double(r(in: 0.45...0.85)), size: r(in: 4...9) + width * 0.2,
                            color: color, angle: r(in: 0...(.pi / 4)), spin: 0, phase: r(in: 0...(2 * .pi)), effect: effect)
        case .code:
            return Particle(position: CGPoint(x: p.x + r(in: -8...8), y: p.y + r(in: -4...4)),
                            velocity: CGVector(dx: r(in: -14...14), dy: r(in: -30 ... -5)),
                            born: now, life: Double(r(in: 1.3...1.9)), size: [11, 13, 15].randomElement()!,
                            color: color, angle: 0, spin: 0, phase: 0, effect: effect,
                            seed: Int.random(in: 0..<LaserEffect.codeGlyphs.count))
        case .binary:
            return Particle(position: CGPoint(x: p.x + r(in: -6...6), y: p.y + r(in: -3...3)),
                            velocity: CGVector(dx: 0, dy: r(in: -120 ... -55)),
                            born: now, life: Double(r(in: 1.0...1.7)), size: [10, 12, 14].randomElement()!,
                            color: color, angle: 0, spin: 0, phase: 0, effect: effect,
                            seed: Int.random(in: 0..<1_000_000))
        case .none:
            return Particle(position: p, velocity: .zero, born: now, life: 0, size: 0, color: color,
                            angle: 0, spin: 0, phase: 0, effect: .none)
        }
    }

    /// dt초만큼 움직인다.
    mutating func step(_ dt: CGFloat, now: TimeInterval) {
        switch effect {
        case .stars:
            velocity.dy -= 320 * dt
            velocity.dx *= 1 - 0.8 * dt
        case .snow:
            let age = CGFloat(now - born)
            velocity.dx = 18 * sin(phase + age * 2.6)
            velocity.dy = max(velocity.dy - 15 * dt, -70)
        case .sparkles:
            velocity.dx *= 1 - 2.5 * dt
            velocity.dy *= 1 - 2.5 * dt
        case .code:
            velocity.dy = max(velocity.dy - 90 * dt, -170)
            velocity.dx *= 1 - 1.2 * dt
        case .binary, .none:
            break
        }
        position.x += velocity.dx * dt
        position.y += velocity.dy * dt
        angle += spin * dt
    }

    @MainActor func draw(now: TimeInterval, opacity: CGFloat) {
        let age = CGFloat((now - born) / life)
        guard age < 1 else { return }
        // 마지막 40% 동안 흐려진다.
        let fade = age < 0.6 ? 1 : 1 - (age - 0.6) / 0.4
        switch effect {
        case .stars:
            let s = size * (age < 0.6 ? 1 : 0.5 + 0.5 * fade)
            let path = Particle.starPath(points: 5, outer: s, inner: s * 0.45, angle: angle, at: position)
            color.withAlphaComponent(fade * opacity).setFill()
            path.fill()
            NSColor(white: 1, alpha: 0.55 * fade * opacity).setFill()
            Particle.starPath(points: 5, outer: s * 0.4, inner: s * 0.18, angle: angle, at: position).fill()
        case .snow:
            let s = size
            let rect = CGRect(x: position.x - s / 2, y: position.y - s / 2, width: s, height: s)
            // 흰 바탕에서도 보이게 아주 옅은 회청색 테두리를 두른다.
            NSColor(srgbRed: 0.45, green: 0.58, blue: 0.78, alpha: 0.7 * fade * opacity).setStroke()
            let dot = NSBezierPath(ovalIn: rect)
            dot.lineWidth = 0.8
            dot.stroke()
            color.withAlphaComponent(0.95 * fade * opacity).setFill()
            dot.fill()
            if s > 5 {
                let flake = NSBezierPath()
                for k in 0..<3 {
                    let a = angle + CGFloat(k) * .pi / 3
                    let d = CGVector(dx: cos(a) * s * 0.95, dy: sin(a) * s * 0.95)
                    flake.move(to: CGPoint(x: position.x - d.dx, y: position.y - d.dy))
                    flake.line(to: CGPoint(x: position.x + d.dx, y: position.y + d.dy))
                }
                flake.lineWidth = 0.9
                flake.lineCapStyle = .round
                NSColor(white: 1, alpha: 0.9 * fade * opacity).setStroke()
                flake.stroke()
            }
        case .sparkles:
            let twinkle = 0.55 + 0.45 * sin(phase + age * 14)
            let s = size * twinkle * (0.4 + 0.6 * fade)
            color.withAlphaComponent(fade * opacity).setFill()
            Particle.starPath(points: 4, outer: s, inner: s * 0.22, angle: angle, at: position).fill()
            NSColor(white: 1, alpha: 0.85 * fade * opacity).setFill()
            let c = s * 0.25
            NSBezierPath(ovalIn: CGRect(x: position.x - c, y: position.y - c, width: c * 2, height: c * 2)).fill()
        case .code:
            let image = GlyphCache.image(LaserEffect.codeGlyphs[seed % LaserEffect.codeGlyphs.count], color: color, size: size)
            image.draw(at: CGPoint(x: position.x - image.size.width / 2, y: position.y - image.size.height / 2),
                       from: .zero, operation: .sourceOver, fraction: fade * opacity)
        case .binary:
            // 떨어지는 맨 아래 글자와 그 위로 점점 흐려지는 꼬리 셋. 글자마다 0.1초쯤마다 0과 1이 바뀐다.
            let tick = Int((now - born) * 10)
            for k in 0..<4 {
                let bit = Particle.mix(seed &+ k &* 7349 &+ tick &* 31337) & 1
                let image = GlyphCache.image(bit == 0 ? "0" : "1", color: color, size: size)
                let alpha = fade * opacity * (1 - 0.25 * CGFloat(k))
                let y = position.y + CGFloat(k) * size * 1.05
                image.draw(at: CGPoint(x: position.x - image.size.width / 2, y: y - image.size.height / 2),
                           from: .zero, operation: .sourceOver, fraction: alpha)
            }
        case .none:
            break
        }
    }

    private static func mix(_ value: Int) -> Int {
        var x = UInt64(bitPattern: Int64(value))
        x ^= x >> 33
        x = x &* 0xff51afd7ed558ccd
        x ^= x >> 33
        return Int(x & 0xffff)
    }

    static func starPath(points: Int, outer: CGFloat, inner: CGFloat, angle: CGFloat, at c: CGPoint) -> NSBezierPath {
        let path = NSBezierPath()
        for k in 0..<(points * 2) {
            let r = k.isMultiple(of: 2) ? outer : inner
            let a = angle + CGFloat(k) * .pi / CGFloat(points) + .pi / 2
            let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
            if k == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.close()
        return path
    }
}

/// 코드·0·1 효과의 글자 그림. 글자마다 CoreText로 매번 그리면 무거워서 색(채널당 16단계)·크기별로 한 번만 그려 둔다.
/// 바탕이 밝든 어둡든 읽히게 반대 밝기의 얇은 테두리와 번짐을 넣는다.
@MainActor
enum GlyphCache {
    private static var images: [String: NSImage] = [:]

    static func image(_ text: String, color: NSColor, size: CGFloat) -> NSImage {
        let c = color.usingColorSpace(.sRGB) ?? .white
        func q(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 15).rounded()) }
        let (r, g, b) = (q(c.redComponent), q(c.greenComponent), q(c.blueComponent))
        let key = "\(text)|\(r),\(g),\(b)|\(Int(size))"
        if let hit = images[key] { return hit }
        if images.count > 800 { images.removeAll() }

        let fill = NSColor(srgbRed: CGFloat(r) / 15, green: CGFloat(g) / 15, blue: CGFloat(b) / 15, alpha: 1)
        let light = Item.isLight(fill)
        let shadow = NSShadow()
        shadow.shadowColor = light ? NSColor(white: 0, alpha: 0.45) : NSColor(white: 1, alpha: 0.45)
        shadow.shadowBlurRadius = 1.2
        shadow.shadowOffset = .zero
        let text = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .bold),
            .foregroundColor: fill,
            .strokeColor: light ? NSColor(white: 0, alpha: 0.5) : NSColor(white: 1, alpha: 0.5),
            .strokeWidth: -3.0,
            .shadow: shadow,
        ])
        let pad: CGFloat = 3
        let box = text.size()
        let image = NSImage(size: NSSize(width: ceil(box.width + pad * 2), height: ceil(box.height + pad * 2)), flipped: false) { _ in
            text.draw(at: CGPoint(x: pad, y: pad))
            return true
        }
        images[key] = image
        return image
    }
}
