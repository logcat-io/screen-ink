import AppKit

enum Tool: String, CaseIterable {
    case pen, line, arrow, rect, ellipse, text, eraser, hand

    var symbol: String {
        switch self {
        case .pen: return "scribble"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .eraser: return "eraser"
        case .hand: return "hand.raised"
        }
    }
}

@MainActor
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("ScreenInkSettingsDidChange")

    static let slotCount = 8

    private let defaults = UserDefaults.standard

    var tool: Tool { didSet { defaults.set(tool.rawValue, forKey: "tool"); notify() } }
    var colorIndex: Int { didSet { defaults.set(colorIndex, forKey: "colorIndex"); notify() } }
    var width: CGFloat { didSet { defaults.set(Double(width), forKey: "width"); notify() } }
    var eraserRadius: CGFloat { didSet { defaults.set(Double(eraserRadius), forKey: "eraserRadius"); notify() } }
    var flashlightRadius: CGFloat { didSet { defaults.set(Double(flashlightRadius), forKey: "flashlightRadius"); notify() } }
    var halo: Bool { didSet { defaults.set(halo, forKey: "halo"); notify() } }
    var ghost: Bool { didSet { defaults.set(ghost, forKey: "ghost"); notify() } }
    var flashlight = false { didSet { notify() } }
    var whiteboard = false { didSet { notify() } }
    /// 사라지는 잉크: 그린 지 fadeDelay초가 지난 부분부터 fadeDuration초 동안 가늘어지며 사라진다.
    /// 펜 획은 점마다 그린 시각을 따로 재서 먼저 그린 꼬리부터 사라진다.
    var fading: Bool { didSet { defaults.set(fading, forKey: "fading"); notify() } }
    var fadeDelay: Double { didSet { defaults.set(fadeDelay, forKey: "fadeDelay"); notify() } }
    var fadeDuration: Double { didSet { defaults.set(fadeDuration, forKey: "fadeDuration"); notify() } }
    static let defaultFadeDelay: Double = 0.25
    static let defaultFadeDuration: Double = 0.3
    static let fadeDelayRange: ClosedRange<Double> = 0...3
    static let fadeDurationRange: ClosedRange<Double> = 0.1...2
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

    private init() {
        let d = UserDefaults.standard
        tool = Tool(rawValue: d.string(forKey: "tool") ?? "") ?? .pen
        let index = d.object(forKey: "colorIndex") as? Int ?? 0
        colorIndex = (0..<Settings.slotCount).contains(index) ? index : 0
        let saved = (d.stringArray(forKey: "palette") ?? []).compactMap(NSColor.init(hex:))
        palette = saved.count == Settings.slotCount ? saved : PalettePreset.standard.colors
        width = CGFloat(d.object(forKey: "width") as? Double ?? 4)
        eraserRadius = CGFloat(d.object(forKey: "eraserRadius") as? Double ?? 16)
        flashlightRadius = CGFloat(d.object(forKey: "flashlightRadius") as? Double ?? 120)
        halo = d.bool(forKey: "halo")
        ghost = d.bool(forKey: "ghost")
        fading = d.bool(forKey: "fading")
        let delay = d.object(forKey: "fadeDelay") as? Double ?? Settings.defaultFadeDelay
        fadeDelay = min(max(delay, Settings.fadeDelayRange.lowerBound), Settings.fadeDelayRange.upperBound)
        let duration = d.object(forKey: "fadeDuration") as? Double ?? Settings.defaultFadeDuration
        fadeDuration = min(max(duration, Settings.fadeDurationRange.lowerBound), Settings.fadeDurationRange.upperBound)
    }

    private func notify() {
        NotificationCenter.default.post(name: Settings.didChange, object: nil)
    }
}

extension CGFloat {
    func clamped(_ lower: CGFloat, _ upper: CGFloat) -> CGFloat { Swift.min(Swift.max(self, lower), upper) }
}
