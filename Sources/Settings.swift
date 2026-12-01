import AppKit

enum Tool: String, CaseIterable {
    case pen, highlighter, laser, line, arrow, rect, roundRect, circle, ellipse, text, eraser, hand

    var symbol: String {
        switch self {
        case .pen: return "scribble"
        case .highlighter: return "highlighter"
        case .laser: return "laser.burst"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .roundRect: return "app"
        case .circle: return "circle"
        case .ellipse: return "oval"
        case .text: return "textformat"
        case .eraser: return "eraser"
        case .hand: return "hand.raised"
        }
    }

    /// 굵기를 함께 쓰는 묶음. 펜을 굵게 해도 형광펜·레이저·도형은 제 굵기를 지킨다.
    var widthGroup: WidthGroup {
        switch self {
        case .pen, .eraser, .hand: return .pen
        case .highlighter: return .highlighter
        case .laser: return .laser
        case .line, .arrow, .rect, .roundRect, .circle, .ellipse: return .shapes
        case .text: return .text
        }
    }

    /// 사각형·원처럼 끌어서 상자를 만드는 도형인가.
    var isBoxShape: Bool { self == .rect || self == .roundRect || self == .circle || self == .ellipse }
}

/// 도구 묶음별 굵기. 지우개·이동은 펜 굵기를 따른다(번호 배지 크기에 쓰인다).
enum WidthGroup: String, CaseIterable {
    case pen, highlighter, laser, shapes, text

    var title: String {
        switch self {
        case .pen: return "펜"
        case .highlighter: return "형광펜"
        case .laser: return "레이저"
        case .shapes: return "도형"
        case .text: return "글자"
        }
    }

    var symbol: String {
        switch self {
        case .pen: return "scribble"
        case .highlighter: return "highlighter"
        case .laser: return "laser.burst"
        case .shapes: return "square.on.circle"
        case .text: return "textformat"
        }
    }

    var range: ClosedRange<CGFloat> { self == .highlighter ? 6...80 : 1...40 }
}

/// 닫힌 도형(사각형·원)의 속 채우기.
enum ShapeFill: String, CaseIterable {
    case none, soft, solid

    var title: String {
        switch self {
        case .none: return "윤곽선"
        case .soft: return "반투명"
        case .solid: return "채움"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "square.dashed"
        case .soft: return "square.lefthalf.filled"
        case .solid: return "square.fill"
        }
    }
}

@MainActor
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("ScreenInkSettingsDidChange")

    static let slotCount = 8

    private let defaults: UserDefaults

    var tool: Tool { didSet { defaults.set(tool.rawValue, forKey: "tool"); notify() } }
    var colorIndex: Int { didSet { defaults.set(colorIndex, forKey: "colorIndex"); notify() } }
    private var widths: [WidthGroup: CGFloat]

    func width(for group: WidthGroup) -> CGFloat { widths[group] ?? 4 }

    func setWidth(_ value: CGFloat, for group: WidthGroup) {
        let clamped = value.clamped(group.range.lowerBound, group.range.upperBound)
        guard widths[group] != clamped else { return }
        widths[group] = clamped
        defaults.set(Double(clamped), forKey: "width.\(group.rawValue)")
        notify()
    }

    /// 지금 도구 묶음의 굵기. 형광펜은 칠해지는 너비 그대로다.
    var width: CGFloat {
        get { width(for: tool.widthGroup) }
        set { setWidth(newValue, for: tool.widthGroup) }
    }

    var widthRange: ClosedRange<CGFloat> { tool.widthGroup.range }
    var eraserRadius: CGFloat { didSet { defaults.set(Double(eraserRadius), forKey: "eraserRadius"); notify() } }
    var flashlightRadius: CGFloat { didSet { defaults.set(Double(flashlightRadius), forKey: "flashlightRadius"); notify() } }
    /// 커서 헤일로는 그리기가 꺼져 있어도 보이므로, 앱을 다시 켤 때마다 꺼진 채 시작한다(손전등·화이트보드와 같다).
    var halo = false { didSet { notify() } }
    var ghost: Bool { didSet { defaults.set(ghost, forKey: "ghost"); notify() } }
    var flashlight = false { didSet { notify() } }
    var whiteboard = false { didSet { notify() } }
    /// 레이저 도구: 그린 지 fadeDelay초가 지난 부분부터 fadeDuration초 동안 가늘어지며 사라진다.
    /// 점마다 그린 시각을 따로 재서 먼저 그린 꼬리부터 사라진다.
    var fadeDelay: Double { didSet { defaults.set(fadeDelay, forKey: "fadeDelay"); notify() } }
    var fadeDuration: Double { didSet { defaults.set(fadeDuration, forKey: "fadeDuration"); notify() } }
    static let defaultFadeDelay: Double = 0.25
    static let defaultFadeDuration: Double = 0.3
    static let fadeDelayRange: ClosedRange<Double> = 0...3
    static let fadeDurationRange: ClosedRange<Double> = 0.1...2
    /// 레이저 꾸미기: 색(지금 색 또는 그라데이션), 진하기, 네온 글로우, 떨어지는 장식.
    var laserGradient: String { didSet { defaults.set(laserGradient, forKey: "laserGradient"); notify() } }
    var laserOpacity: Double { didSet { defaults.set(laserOpacity, forKey: "laserOpacity"); notify() } }
    var laserGlow: Bool { didSet { defaults.set(laserGlow, forKey: "laserGlow"); notify() } }
    var laserEffect: LaserEffect { didSet { defaults.set(laserEffect.rawValue, forKey: "laserEffect"); notify() } }
    var shapeFill: ShapeFill { didSet { defaults.set(shapeFill.rawValue, forKey: "shapeFill"); notify() } }
    static let laserOpacityRange: ClosedRange<Double> = 0.2...1
    /// 숫자 키 1–8에 붙는 색 8칸. 칸마다 바꿀 수 있고 반투명도 된다.
    var palette: [NSColor] { didSet { defaults.set(palette.map(\.hexString), forKey: "palette"); notify() } }

    var color: NSColor { palette[colorIndex] }

    func setColor(_ color: NSColor, at slot: Int) {
        guard palette.indices.contains(slot) else { return }
        palette[slot] = color
    }

    func apply(_ preset: PalettePreset) {
        palette = preset.colors
    }

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        tool = Tool(rawValue: d.string(forKey: "tool") ?? "") ?? .pen
        let index = d.object(forKey: "colorIndex") as? Int ?? 0
        colorIndex = (0..<Settings.slotCount).contains(index) ? index : 0
        let saved = (d.stringArray(forKey: "palette") ?? []).compactMap(NSColor.init(hex:))
        palette = saved.count == Settings.slotCount ? PalettePreset.upgraded(saved) : PalettePreset.standard.colors
        // 0.10.0까지는 굵기가 하나였다. 그 값을 펜·레이저·도형·글자의 시작값으로 삼는다.
        let shared = Self.number(d, "width", fallback: 4, range: 1...40)
        var widths: [WidthGroup: CGFloat] = [:]
        for group in WidthGroup.allCases {
            let range = Double(group.range.lowerBound)...Double(group.range.upperBound)
            widths[group] = CGFloat(Self.number(d, "width.\(group.rawValue)",
                                                fallback: group == .highlighter ? 22 : shared, range: range))
        }
        self.widths = widths
        eraserRadius = CGFloat(Self.number(d, "eraserRadius", fallback: 16, range: 4...150))
        flashlightRadius = CGFloat(Self.number(d, "flashlightRadius", fallback: 120, range: 30...800))
        d.removeObject(forKey: "halo")  // 0.9.0까지 저장하던 값. 남아 있으면 지운다.
        ghost = d.bool(forKey: "ghost")
        fadeDelay = Self.number(d, "fadeDelay", fallback: Self.defaultFadeDelay, range: Self.fadeDelayRange)
        fadeDuration = Self.number(d, "fadeDuration", fallback: Self.defaultFadeDuration, range: Self.fadeDurationRange)
        laserGradient = LaserGradient.find(d.string(forKey: "laserGradient") ?? "").id
        laserOpacity = Self.number(d, "laserOpacity", fallback: 1, range: Self.laserOpacityRange)
        laserGlow = d.bool(forKey: "laserGlow")
        laserEffect = LaserEffect(rawValue: d.string(forKey: "laserEffect") ?? "") ?? .none
        shapeFill = ShapeFill(rawValue: d.string(forKey: "shapeFill") ?? "") ?? .none
    }

    private static func number(_ defaults: UserDefaults, _ key: String, fallback: Double,
                               range: ClosedRange<Double>) -> Double {
        guard let value = defaults.object(forKey: key) as? Double, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private func notify() {
        NotificationCenter.default.post(name: Settings.didChange, object: nil)
    }
}

extension CGFloat {
    func clamped(_ lower: CGFloat, _ upper: CGFloat) -> CGFloat { Swift.min(Swift.max(self, lower), upper) }
}
