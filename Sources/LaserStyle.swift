import AppKit

/// 레이저 색. "지금 색"이면 팔레트에서 고른 색 하나, 나머지는 획을 따라 흐르는 그라데이션이다.
struct LaserGradient {
    let id: String
    let name: String
    let hexes: [String]

    var colors: [NSColor] { hexes.compactMap(NSColor.init(hex:)) }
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
    ]

    static func find(_ id: String) -> LaserGradient { all.first { $0.id == id } ?? solid }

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
    case none, stars, snow, sparkles

    var title: String {
        switch self {
        case .none: return "없음"
        case .stars: return "별"
        case .snow: return "눈"
        case .sparkles: return "반짝이"
        }
    }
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
        case .none:
            break
        }
        position.x += velocity.dx * dt
        position.y += velocity.dy * dt
        angle += spin * dt
    }

    func draw(now: TimeInterval, opacity: CGFloat) {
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
        case .none:
            break
        }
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
