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

    /// 입력기(한글·영문)와 무관하게 동작하도록 문자 대신 물리 키 코드로 매핑한다.
    var keyCode: UInt16 {
        switch self {
        case .pen: return 35      // P
        case .line: return 37     // L
        case .arrow: return 0     // A
        case .rect: return 15     // R
        case .ellipse: return 31  // O
        case .text: return 17     // T
        case .eraser: return 14   // E
        case .hand: return 4      // H
        }
    }
}

@MainActor
final class Settings {
    static let shared = Settings()
    static let didChange = Notification.Name("ScreenInkSettingsDidChange")

    static let palette: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.23, blue: 0.19, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.58, blue: 0.00, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.84, blue: 0.04, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1),
        NSColor(srgbRed: 0.04, green: 0.52, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 0.69, green: 0.32, blue: 0.87, alpha: 1),
        NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 0.00, green: 0.00, blue: 0.00, alpha: 1),
    ]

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

    var color: NSColor { Settings.palette[colorIndex] }

    private init() {
        let d = UserDefaults.standard
        tool = Tool(rawValue: d.string(forKey: "tool") ?? "") ?? .pen
        let index = d.object(forKey: "colorIndex") as? Int ?? 0
        colorIndex = Settings.palette.indices.contains(index) ? index : 0
        width = CGFloat(d.object(forKey: "width") as? Double ?? 4)
        eraserRadius = CGFloat(d.object(forKey: "eraserRadius") as? Double ?? 16)
        flashlightRadius = CGFloat(d.object(forKey: "flashlightRadius") as? Double ?? 120)
        halo = d.bool(forKey: "halo")
        ghost = d.bool(forKey: "ghost")
    }

    private func notify() {
        NotificationCenter.default.post(name: Settings.didChange, object: nil)
    }
}

extension CGFloat {
    func clamped(_ lower: CGFloat, _ upper: CGFloat) -> CGFloat { Swift.min(Swift.max(self, lower), upper) }
}
