import AppKit

/// 레이저 색. "지금 색"이면 팔레트에서 고른 색 하나, 나머지는 획을 따라 흐르는 그라데이션이다.
struct LaserGradient {
    let id: String
    let name: String
    let hexes: [String]
    /// 켜면 본 획 둘레에 그 자리 색의 반대 밝기로 테두리를 두른다.
    /// 흑백처럼 흰색·검은색이 섞인 획이 흰 화면에서도, 검은 화면에서도 끊기지 않고 보이게 한다.
    let invertedEdge: Bool
    /// 한 바퀴를 OKLab에서 고르게 나눈 색표. 획을 그릴 때마다 색 공간을 바꾸지 않고 여기서 집는다.
    private let ramp: [NSColor]
    private static let rampSize = 192

    init(id: String, name: String, hexes: [String], invertedEdge: Bool = false) {
        self.id = id
        self.name = name
        self.hexes = hexes
        self.invertedEdge = invertedEdge
        let stops = hexes.compactMap(NSColor.init(hex:))
        if stops.count > 1 {
            let n = LaserGradient.rampSize
            ramp = (0..<n).map { k in
                let position = CGFloat(k) / CGFloat(n) * CGFloat(stops.count)
                let i = Int(position) % stops.count
                return OKLab.mix(stops[i], stops[(i + 1) % stops.count], position - CGFloat(Int(position)))
            }
        } else {
            ramp = stops
        }
    }

    var colors: [NSColor] { hexes.compactMap(NSColor.init(hex:)) }
    var edgeColors: [NSColor] { colors.map(LaserGradient.inverted) }
    /// 미리보기용: 한 바퀴를 n칸으로 나눈 색(첫 색으로 돌아오기 전까지).
    func previewColors(_ n: Int = 12) -> [NSColor] {
        guard ramp.count > 1 else { return ramp }
        return (0..<n).map { ramp[$0 * ramp.count / n] }
    }

    static func inverted(_ color: NSColor) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? .black
        return NSColor(srgbRed: 1 - c.redComponent, green: 1 - c.greenComponent, blue: 1 - c.blueComponent, alpha: c.alphaComponent)
    }
    var isSolid: Bool { hexes.isEmpty }

    /// 그라데이션 한 바퀴의 길이(pt). 이 거리를 그으면 색이 처음으로 돌아온다.
    static let period: CGFloat = 420

    static let solid = LaserGradient(id: "solid", name: L("지금 색", "Current"), hexes: [])
    /// 색마다 밝기·채도를 맞춰 골랐다. id는 저장값이라 이름이 바뀌어도 그대로 둔다.
    static let all: [LaserGradient] = [
        solid,
        LaserGradient(id: "rainbow", name: L("프리즘", "Prism"), hexes: ["FF6B6B", "FFA94D", "FFD43B", "69DB7C", "4DABF7", "9775FA", "F783AC"]),
        LaserGradient(id: "aurora", name: L("오로라", "Aurora"), hexes: ["3DF5C8", "38BDF8", "818CF8", "C084FC"]),
        LaserGradient(id: "ocean", name: L("심해", "Deep sea"), hexes: ["7DF9FF", "3B9EFF", "4F46E5", "2DD4BF"]),
        LaserGradient(id: "sunset", name: L("노을", "Sunset"), hexes: ["FF9A6B", "FF5E8A", "C86BFA", "FFB86B"]),
        LaserGradient(id: "flame", name: L("불씨", "Ember"), hexes: ["FF5A36", "FF8F3D", "FFC857", "FF6F3D"]),
        LaserGradient(id: "champagne", name: L("샴페인", "Champagne"), hexes: ["FFF3D1", "F2C46D", "C99235", "FFE2A0"]),
        LaserGradient(id: "candy", name: L("로즈 골드", "Rose gold"), hexes: ["FFC9BA", "EE9A86", "C9677A", "F6B4A4"]),
        LaserGradient(id: "cyber", name: L("사이버", "Cyber"), hexes: ["FF3CAC", "8B5CF6", "2B86FF", "2EF2FF"]),
        LaserGradient(id: "mono", name: L("흑백", "Mono"), hexes: ["F5F5F7", "1D1D1F"], invertedEdge: true),
        LaserGradient(id: "terminal", name: L("터미널", "Terminal"), hexes: ["5CFF7A", "00C46A", "B4FFD0"]),
    ]

    static func find(_ id: String) -> LaserGradient {
        let id = id == "ink" ? "mono" : id  // 0.7.0의 "검은 선"은 흑백으로 합쳤다.
        return all.first { $0.id == id } ?? solid
    }

    /// t는 0...1 한 바퀴 위치. 마지막 색에서 첫 색으로 다시 이어져 끊김 없이 돈다.
    func color(at t: CGFloat, fallback: NSColor) -> NSColor {
        guard ramp.count > 1 else { return ramp.first ?? fallback }
        var u = t.truncatingRemainder(dividingBy: 1)
        if u < 0 { u += 1 }
        return ramp[min(Int(u * CGFloat(ramp.count)), ramp.count - 1)]
    }
}

/// 사람 눈에 고른 색 공간(OKLab). sRGB에서 바로 섞으면 빨강→초록 사이가 탁한 갈색이 되는데, 여기서 섞으면 맑게 이어진다.
enum OKLab {
    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let x = lab(a), y = lab(b)
        let alpha = (a.usingColorSpace(.sRGB)?.alphaComponent ?? 1) * (1 - t) + (b.usingColorSpace(.sRGB)?.alphaComponent ?? 1) * t
        return color(L: x.0 + (y.0 - x.0) * t, a: x.1 + (y.1 - x.1) * t, b: x.2 + (y.2 - x.2) * t, alpha: alpha)
    }

    static func lab(_ color: NSColor) -> (CGFloat, CGFloat, CGFloat) {
        let c = color.usingColorSpace(.sRGB) ?? .black
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(c.redComponent), g = linear(c.greenComponent), b = linear(c.blueComponent)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }

    static func color(L: CGFloat, a: CGFloat, b: CGFloat, alpha: CGFloat = 1) -> NSColor {
        let l = pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        func gamma(_ v: CGFloat) -> CGFloat {
            let v = min(max(v, 0), 1)
            return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return NSColor(srgbRed: gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                       green: gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                       blue: gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
                       alpha: alpha)
    }

    /// 같은 색상을 유지한 채 밝게(amount 0...1). 입자의 빛나는 가운데에 쓴다.
    static func lighten(_ color: NSColor, _ amount: CGFloat) -> NSColor {
        let (L, a, b) = lab(color)
        let alpha = color.usingColorSpace(.sRGB)?.alphaComponent ?? 1
        return OKLab.color(L: L + (1 - L) * amount, a: a * (1 - amount * 0.6), b: b * (1 - amount * 0.6), alpha: alpha)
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
        case .none: return L("없음", "None")
        case .stars: return L("별", "Stars")
        case .snow: return L("눈", "Snow")
        case .sparkles: return L("반짝이", "Glitter")
        case .code: return L("코드", "Code")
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
        var rng = SystemRandomNumberGenerator()
        return make(effect, at: p, color: color, width: width, now: now, using: &rng)
    }

    /// 미리보기는 씨앗을 고정한 난수로 만들어 설정을 바꿔도 입자 자리가 흔들리지 않게 한다.
    static func make<G: RandomNumberGenerator>(_ effect: LaserEffect, at p: CGPoint, color: NSColor, width: CGFloat,
                                               now: TimeInterval, using rng: inout G) -> Particle {
        func r(in range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range, using: &rng) }
        switch effect {
        case .stars:
            // 가늘고 긴 빛살의 네 갈래 별. 천천히 떨어지며 반짝인다.
            return Particle(position: CGPoint(x: p.x + r(in: -5...5), y: p.y + r(in: -5...5)),
                            velocity: CGVector(dx: r(in: -40...40), dy: r(in: 0...60)),
                            born: now, life: Double(r(in: 1.0...1.7)), size: r(in: 6...13) + width * 0.25,
                            color: color, angle: r(in: -0.25...0.25), spin: r(in: -0.8...0.8), phase: r(in: 0...(2 * .pi)),
                            effect: effect)
        case .snow:
            // 크고 흐린 송이는 앞, 작고 또렷한 송이는 뒤에 있는 것처럼.
            let depth = r(in: 0...1)
            return Particle(position: CGPoint(x: p.x + r(in: -10...10), y: p.y + r(in: -6...6)),
                            velocity: CGVector(dx: r(in: -10...10), dy: -(18 + 22 * depth)),
                            born: now, life: Double(r(in: 2.0...3.0)), size: 3 + 6 * depth,
                            color: NSColor(srgbRed: 0.96, green: 0.98, blue: 1, alpha: 1),
                            angle: 0, spin: 0, phase: r(in: 0...(2 * .pi)), effect: effect)
        case .sparkles:
            // 금가루처럼 작은 점이 퍼졌다가 반짝이며 꺼진다.
            let a = r(in: 0...(2 * .pi)), speed = r(in: 15...55)
            return Particle(position: CGPoint(x: p.x + r(in: -5...5), y: p.y + r(in: -5...5)),
                            velocity: CGVector(dx: cos(a) * speed, dy: sin(a) * speed),
                            born: now, life: Double(r(in: 0.55...1.05)), size: r(in: 3...5.5) + width * 0.12,
                            color: color, angle: 0, spin: 0, phase: r(in: 0...(2 * .pi)), effect: effect)
        case .code:
            return Particle(position: CGPoint(x: p.x + r(in: -8...8), y: p.y + r(in: -4...4)),
                            velocity: CGVector(dx: r(in: -14...14), dy: r(in: -30 ... -5)),
                            born: now, life: Double(r(in: 1.3...1.9)), size: [11, 12, 14].randomElement(using: &rng)!,
                            color: color, angle: 0, spin: 0, phase: 0, effect: effect,
                            seed: Int.random(in: 0..<LaserEffect.codeGlyphs.count, using: &rng))
        case .binary:
            return Particle(position: CGPoint(x: p.x + r(in: -6...6), y: p.y + r(in: -3...3)),
                            velocity: CGVector(dx: 0, dy: r(in: -120 ... -55)),
                            born: now, life: Double(r(in: 1.0...1.7)), size: [10, 11, 13].randomElement(using: &rng)!,
                            color: color, angle: 0, spin: 0, phase: 0, effect: effect,
                            seed: Int.random(in: 0..<1_000_000, using: &rng))
        case .none:
            return Particle(position: p, velocity: .zero, born: now, life: 0, size: 0, color: color,
                            angle: 0, spin: 0, phase: 0, effect: .none)
        }
    }

    /// dt초만큼 움직인다.
    mutating func step(_ dt: CGFloat, now: TimeInterval) {
        switch effect {
        case .stars:
            velocity.dy -= 140 * dt
            velocity.dx *= 1 - 1.2 * dt
        case .snow:
            let age = CGFloat(now - born)
            velocity.dx = 14 * sin(phase + age * 2.2)
            velocity.dy = max(velocity.dy - 6 * dt, -60)
        case .sparkles:
            velocity.dx *= 1 - 3 * dt
            velocity.dy = velocity.dy * (1 - 3 * dt) - 20 * dt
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
        guard age >= 0, age < 1 else { return }
        // 처음 8%에 피어나고 마지막 40% 동안 흐려진다.
        let fade = min(1, age / 0.08) * (age < 0.6 ? 1 : 1 - (age - 0.6) / 0.4)
        switch effect {
        case .stars:
            let twinkle = 0.8 + 0.2 * sin(phase + age * 18)
            let s = size * twinkle * (age < 0.6 ? 1 : 0.6 + 0.4 * fade)
            Sprites.star(color).draw(centeredAt: position, size: s * 2.6, angle: angle, alpha: fade * opacity)
        case .snow:
            let flicker = 0.85 + 0.15 * sin(phase + age * 6)
            Sprites.flake.draw(centeredAt: position, size: size * 2.2, angle: 0, alpha: fade * opacity * flicker)
        case .sparkles:
            let twinkle = max(0, sin(phase + age * 22))
            let s = size * (0.6 + 0.4 * twinkle)
            Sprites.glint(color).draw(centeredAt: position, size: s * 4, angle: 0, alpha: fade * opacity * (0.5 + 0.5 * twinkle))
        case .code:
            GlyphCache.glyph(LaserEffect.codeGlyphs[seed % LaserEffect.codeGlyphs.count], color: color, size: size)
                .draw(centeredAt: position, alpha: fade * opacity)
        case .binary:
            // 떨어지는 맨 아래 글자와 그 위로 점점 흐려지는 꼬리 셋. 글자마다 0.1초쯤마다 0과 1이 바뀐다.
            let tick = Int((now - born) * 10)
            for k in 0..<4 {
                let bit = Particle.mix(seed &+ k &* 7349 &+ tick &* 31337) & 1
                let alpha = fade * opacity * (1 - 0.25 * CGFloat(k))
                GlyphCache.glyph(bit == 0 ? "0" : "1", color: color, size: size)
                    .draw(centeredAt: CGPoint(x: position.x, y: position.y + CGFloat(k) * size * 1.05), alpha: alpha)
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
}

/// 입자 그림. 빛 번짐(방사형 그라데이션)을 입자마다 그리면 무거워서 색(채널당 16단계)별로 한 번 그려 두고 크기만 바꿔 찍는다.
/// 흰 화면에서도 보이게 입자 아래에 아주 옅은 그림자를 깐다.
@MainActor
enum Sprites {
    struct Sprite {
        let image: CGImage
        func draw(centeredAt c: CGPoint, size: CGFloat, angle: CGFloat, alpha: CGFloat) {
            guard alpha > 0.01, size > 0.5, let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.saveGState()
            ctx.setAlpha(min(alpha, 1))
            ctx.translateBy(x: c.x, y: c.y)
            if angle != 0 { ctx.rotate(by: angle) }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: -size / 2, y: -size / 2, width: size, height: size))
            ctx.restoreGState()
        }
    }

    private static var cache: [String: Sprite] = [:]
    private static let pixels = 96

    private static func key(_ kind: String, _ color: NSColor) -> (String, NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .white
        func q(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 15).rounded()) }
        let (r, g, b) = (q(c.redComponent), q(c.greenComponent), q(c.blueComponent))
        return ("\(kind)|\(r),\(g),\(b)", NSColor(srgbRed: CGFloat(r) / 15, green: CGFloat(g) / 15, blue: CGFloat(b) / 15, alpha: 1))
    }

    private static func make(_ key: String, _ paint: (CGContext, CGFloat) -> Void) -> Sprite {
        if let hit = cache[key] { return hit }
        if cache.count > 600 { cache.removeAll() }
        let n = pixels
        let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint(ctx, CGFloat(n))
        let sprite = Sprite(image: ctx.makeImage()!)
        cache[key] = sprite
        return sprite
    }

    private static func radial(_ ctx: CGContext, center: CGPoint, radius: CGFloat, _ stops: [(CGFloat, CGColor)]) {
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray,
                                  locations: stops.map(\.0))!
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    /// 네 갈래 빛살 별: 색 번짐 + 가는 빛살 + 하얀 가운데.
    static func star(_ color: NSColor) -> Sprite {
        let (k, c) = key("star", color)
        return make(k) { ctx, n in
            let m = CGPoint(x: n / 2, y: n / 2)
            let core = OKLab.lighten(c, 0.85)
            ctx.setShadow(offset: .zero, blur: n * 0.03, color: NSColor(white: 0, alpha: 0.16).cgColor)
            radial(ctx, center: m, radius: n * 0.3, [(0, c.withAlphaComponent(0.55).cgColor), (1, c.withAlphaComponent(0).cgColor)])
            let path = CGMutablePath()
            let outer = n * 0.48, inner = n * 0.055
            for i in 0..<8 {
                let r = i.isMultiple(of: 2) ? (i % 4 == 0 ? outer : outer * 0.72) : inner
                let a = CGFloat(i) * .pi / 4 + .pi / 2
                let p = CGPoint(x: m.x + cos(a) * r, y: m.y + sin(a) * r)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            ctx.addPath(path)
            ctx.setFillColor(c.cgColor)
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            radial(ctx, center: m, radius: n * 0.14, [(0, core.cgColor), (0.5, core.withAlphaComponent(0.8).cgColor),
                                                    (1, core.withAlphaComponent(0).cgColor)])
        }
    }

    /// 반짝이 한 점: 하얀 가운데에서 색으로 번진다.
    static func glint(_ color: NSColor) -> Sprite {
        let (k, c) = key("glint", color)
        return make(k) { ctx, n in
            let m = CGPoint(x: n / 2, y: n / 2)
            let core = OKLab.lighten(c, 0.8)
            // 흰 바탕에서 흰 반짝이가 사라지지 않게 가운데 둘레에 옅은 그늘을 먼저 깐다.
            radial(ctx, center: m, radius: n * 0.3, [(0, NSColor(white: 0, alpha: 0.22).cgColor), (0.6, NSColor(white: 0, alpha: 0.12).cgColor),
                                                   (1, NSColor(white: 0, alpha: 0).cgColor)])
            radial(ctx, center: m, radius: n * 0.5, [(0, core.cgColor), (0.2, core.cgColor), (0.32, c.cgColor), (0.55, c.withAlphaComponent(0.3).cgColor),
                                                   (1, c.withAlphaComponent(0).cgColor)])
        }
    }

    /// 눈송이: 가장자리가 부드럽게 풀리는 흰 점. 흰 바탕에서도 보이게 옅은 회청색 그림자를 둔다.
    static var flake: Sprite {
        make("flake") { ctx, n in
            let m = CGPoint(x: n / 2, y: n / 2)
            radial(ctx, center: m, radius: n * 0.5, [(0, NSColor(srgbRed: 0.35, green: 0.45, blue: 0.6, alpha: 0.28).cgColor),
                                                   (1, NSColor(srgbRed: 0.35, green: 0.45, blue: 0.6, alpha: 0).cgColor)])
            radial(ctx, center: m, radius: n * 0.34, [(0, NSColor.white.cgColor), (0.55, NSColor(white: 1, alpha: 0.9).cgColor),
                                                    (1, NSColor(white: 1, alpha: 0).cgColor)])
        }
    }
}

/// 코드·0·1 효과의 글자 그림. 글자마다 CoreText로 매번 그리면 무거워서 색(채널당 16단계)·크기별로 한 번만 그려 둔다.
/// 바탕이 밝든 어둡든 읽히게 반대 밝기의 옅은 번짐을 깐다.
@MainActor
enum GlyphCache {
    struct Glyph {
        let image: CGImage
        let size: CGSize
        func draw(centeredAt c: CGPoint, alpha: CGFloat) {
            guard alpha > 0.01, let ctx = NSGraphicsContext.current?.cgContext else { return }
            ctx.saveGState()
            ctx.setAlpha(min(alpha, 1))
            ctx.draw(image, in: CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height))
            ctx.restoreGState()
        }
    }

    private static var glyphs: [String: Glyph] = [:]

    static func glyph(_ text: String, color: NSColor, size: CGFloat) -> Glyph {
        let c = color.usingColorSpace(.sRGB) ?? .white
        func q(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 15).rounded()) }
        let (r, g, b) = (q(c.redComponent), q(c.greenComponent), q(c.blueComponent))
        let key = "\(text)|\(r),\(g),\(b)|\(Int(size))"
        if let hit = glyphs[key] { return hit }
        if glyphs.count > 800 { glyphs.removeAll() }

        let fill = NSColor(srgbRed: CGFloat(r) / 15, green: CGFloat(g) / 15, blue: CGFloat(b) / 15, alpha: 1)
        let light = Item.isLight(fill)
        let shadow = NSShadow()
        shadow.shadowColor = light ? NSColor(white: 0, alpha: 0.55) : NSColor(white: 1, alpha: 0.5)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = .zero
        let text = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .semibold),
            .foregroundColor: fill,
            .shadow: shadow,
        ])
        let pad: CGFloat = 4, scale: CGFloat = 2
        let box = text.size()
        let pointSize = CGSize(width: ceil(box.width + pad * 2), height: ceil(box.height + pad * 2))
        let ctx = CGContext(data: nil, width: Int(pointSize.width * scale), height: Int(pointSize.height * scale),
                            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        text.draw(at: CGPoint(x: pad, y: pad))
        NSGraphicsContext.restoreGraphicsState()
        let glyph = Glyph(image: ctx.makeImage()!, size: pointSize)
        glyphs[key] = glyph
        return glyph
    }
}

/// 레이저 획 그리기. 캔버스와 설정 미리보기가 같은 코드를 쓴다.
enum LaserStroke {
    /// alphas는 점마다 남은 진하기(0이면 이미 사라짐). 진하기가 줄면 굵기도 함께 줄어든다.
    static func draw(points: [CGPoint], pressures: [CGFloat], alphas: [CGFloat], arrow: Bool,
                     width baseWidth: CGFloat, color solidColor: NSColor, look: LaserLook, in ctx: CGContext) {
        guard !points.isEmpty, points.count == alphas.count, points.count == pressures.count,
              let firstVisible = alphas.firstIndex(where: { $0 > 0 }) else { return }
        let gradient = look.gradient
        let uniformPressure = pressures.allSatisfy { $0 == 1 }

        var distance = [CGFloat](repeating: 0, count: points.count)
        for i in points.indices.dropFirst() {
            distance[i] = distance[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        func color(at d: CGFloat) -> NSColor {
            gradient.isSolid ? solidColor : gradient.color(at: d / LaserGradient.period, fallback: solidColor)
        }
        func width(_ alpha: CGFloat, _ pressure: CGFloat) -> CGFloat {
            let base = uniformPressure ? baseWidth : baseWidth * (0.2 + 0.8 * pressure)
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
        // stride > 1이면 짚은 점을 건너뛰며 성기게 만든다(번짐처럼 넓고 흐린 층용).
        struct Piece { let path: CGPath?; let dot: CGPoint; let width: CGFloat; let color: NSColor; let alpha: CGFloat }
        func makePieces(stride step: Int) -> [Piece] {
            var picked: [Sample] = []
            for (n, sample) in samples.enumerated() where n % step == 0 || n == samples.count - 1 { picked.append(sample) }
            var pieces: [Piece] = []
            func dot(_ sample: Sample, like piece: Piece) -> Piece {
                Piece(path: nil, dot: sample.point, width: piece.width, color: piece.color, alpha: piece.alpha)
            }
            if picked.count == 1 {
                let only = picked[0]
                if only.alpha > 0 {
                    pieces.append(Piece(path: nil, dot: only.point, width: width(only.alpha, only.pressure),
                                        color: color(at: 0), alpha: only.alpha))
                }
                return pieces
            }
            var previousDrawn = false
            for n in 1..<picked.count {
                let a = picked[n - 1], b = picked[n]
                let alpha = (a.alpha + b.alpha) / 2
                guard alpha > 0 else { previousDrawn = false; continue }
                let path = CGMutablePath()
                path.move(to: previousDrawn && n >= 2 ? picked[n - 2].point : a.point)
                if previousDrawn, n >= 2 { path.addLine(to: a.point) }
                path.addLine(to: b.point)
                pieces.append(Piece(path: path, dot: b.point, width: width(alpha, (a.pressure + b.pressure) / 2),
                                    color: color(at: (a.distance + b.distance) / 2), alpha: alpha))
                previousDrawn = true
            }
            // 획의 처음(아직 안 사라졌으면)과 끝만 둥글게. 처음 점은 조각보다 먼저, 끝 점은 나중에 찍는다.
            if let first = pieces.first, firstVisible == 0 { pieces.insert(dot(picked[0], like: first), at: 0) }
            if let last = pieces.last, let end = picked.last { pieces.append(dot(end, like: last)) }
            return pieces
        }
        let pieces = makePieces(stride: 1)
        guard !pieces.isEmpty else { return }

        let reach = baseWidth * (look.glow ? 4.5 : 1.5) + 6
        let visible = points[startIndex...]
        let xs = visible.map(\.x), ys = visible.map(\.y)
        let bounds = CGRect(x: xs.min()! - reach, y: ys.min()! - reach,
                            width: xs.max()! - xs.min()! + reach * 2, height: ys.max()! - ys.min()! + reach * 2)

        func pass(_ pieces: [Piece], in ctx: CGContext, widthScale: CGFloat, extra: CGFloat = 0, paint: (Piece) -> NSColor) {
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
        func pass(widthScale: CGFloat, extra: CGFloat = 0, paint: (Piece) -> NSColor) {
            pass(pieces, in: ctx, widthScale: widthScale, extra: extra, paint: paint)
        }
        func tinted(_ color: NSColor, _ alpha: CGFloat) -> NSColor {
            color.withAlphaComponent(color.alphaComponent * alpha * look.opacity)
        }

        /// 네온 번짐: 넓고 옅은 층을 겹친다. 흐린 빛이라 화면 해상도의 1/3쯤 되는 버퍼에 성기게 그린 뒤 늘려 얹는다.
        /// 늘릴 때 보간이 층 경계를 한 번 더 뭉개서 띠가 덜 보이고, 픽셀 수가 줄어 긴 획도 가볍다.
        func drawGlow() {
            let deviceScale = max(1, abs(ctx.userSpaceToDeviceSpaceTransform.a))
            let density = min(deviceScale, max(0.35, deviceScale * 0.4))
            let w = Int(ceil(bounds.width * density)), h = Int(ceil(bounds.height * density))
            guard w > 0, h > 0,
                  let buffer = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            buffer.scaleBy(x: density, y: density)
            buffer.translateBy(x: -bounds.minX, y: -bounds.minY)
            let coarse = makePieces(stride: 4)
            for scale: CGFloat in [4.6, 3.6, 2.7, 2.0, 1.5] {
                pass(coarse, in: buffer, widthScale: scale) { tinted($0.color, $0.alpha * 0.065) }
            }
            guard let image = buffer.makeImage() else { return }
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.draw(image, in: bounds)
            ctx.restoreGState()
        }

        // 네온: 겹겹이 번지는 빛(넓고 옅게 → 좁고 진하게) → 본 획 → 밝은 심지. 빛이 한 겹이면 띠처럼 보인다.
        if look.glow { drawGlow() }
        // 흑백: 본 획 아래에 그 자리 색과 반대 밝기의 테두리를 깐다.
        if gradient.invertedEdge { pass(widthScale: 1, extra: 3) { tinted(LaserGradient.inverted($0.color), $0.alpha) } }
        pass(widthScale: 1) { tinted($0.color, $0.alpha) }
        if look.glow {
            pass(widthScale: 0.42) { tinted(OKLab.lighten($0.color, 0.75), $0.alpha * 0.95) }
        } else if !gradient.invertedEdge {
            // 글로우가 없어도 가운데를 살짝 밝혀 납작한 띠가 아니라 둥근 빛줄기처럼 보이게 한다.
            pass(widthScale: 0.38) { tinted(OKLab.lighten($0.color, 0.35), $0.alpha * 0.55) }
        }

        if arrow, let headAlpha = alphas.last, headAlpha > 0 {
            let c = tinted(color(at: distance[points.count - 1]), headAlpha)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            c.setFill()
            c.setStroke()
            Item.drawArrowHead(from: Item.point(in: points, before: max(12, baseWidth * 3)),
                               to: points[points.count - 1], width: baseWidth)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

/// 고정 씨앗 난수(SplitMix64). 미리보기 입자 배치를 매번 같게 만든다.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// 설정 패널의 레이저 미리보기 그림. 캔버스와 같은 획·입자 코드로 그린다.
@MainActor
enum LaserPreviewImage {
    static func make(size: CGSize, look: LaserLook, color: NSColor, width: CGFloat, effect: LaserEffect,
                     scale: CGFloat = 2) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return NSImage(size: size) }
        NSGraphicsContext.current = context
        let ctx = context.cgContext

        let w = min(max(width, 3), 9)
        let inset: CGFloat = 18
        var points: [CGPoint] = []
        for k in 0...90 {
            let t = CGFloat(k) / 90
            points.append(CGPoint(x: inset + (size.width - inset * 2) * t,
                                  y: size.height * 0.56 + sin(t * .pi * 2.4) * size.height * 0.2))
        }
        // 앞쪽 꼬리는 사라지는 중인 모습으로.
        let alphas = points.indices.map { min(1, CGFloat($0) / CGFloat(points.count) / 0.3) }
        LaserStroke.draw(points: points, pressures: Array(repeating: 1, count: points.count), alphas: alphas, arrow: false,
                         width: w, color: color, look: look, in: ctx)

        if effect != .none {
            var rng = SeededRandom(state: 7)
            let gradient = look.gradient
            var length: CGFloat = 0
            var next: CGFloat = effect.spacing * 1.6
            for i in 1..<points.count {
                let a = points[i - 1], b = points[i]
                length += hypot(b.x - a.x, b.y - a.y)
                guard length >= next, CGFloat(i) / CGFloat(points.count) > 0.2 else { continue }
                next += effect.spacing * 1.6
                let tint = gradient.isSolid ? color : gradient.color(at: length / LaserGradient.period, fallback: color)
                var particle = Particle.make(effect, at: b, color: tint, width: w, now: 0, using: &rng)
                let age = Double(CGFloat.random(in: 0.1...0.45, using: &rng)) * particle.life
                var t: Double = 0
                while t < age { particle.step(1.0 / 60, now: t); t += 1.0 / 60 }
                particle.draw(now: age, opacity: look.opacity)
            }
        }
        context.flushGraphics()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
