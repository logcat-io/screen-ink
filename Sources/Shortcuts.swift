import AppKit
import Carbon.HIToolbox

/// 키 하나와 수정 키 조합. 문자 대신 물리 키 코드로 저장해서 한글 입력 상태에서도 같은 키로 동작한다.
struct KeyCombo: Codable, Hashable {
    var keyCode: UInt16
    var modifiers: UInt

    static let relevant: NSEvent.ModifierFlags = [.command, .control, .option, .shift]

    init(_ keyCode: Int, _ flags: NSEvent.ModifierFlags = []) {
        self.keyCode = UInt16(keyCode)
        modifiers = flags.intersection(KeyCombo.relevant).rawValue
    }

    init(event: NSEvent) {
        self.init(Int(event.keyCode), event.modifierFlags)
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// 전역 단축키는 다른 앱의 일반 타이핑을 가로채지 않도록 ⌘·⌃·⌥ 중 하나가 있어야 한다.
    var isSafeForGlobal: Bool { !flags.intersection([.command, .control, .option]).isEmpty }

    var carbonModifiers: Int {
        var result = 0
        if flags.contains(.command) { result |= cmdKey }
        if flags.contains(.control) { result |= controlKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.shift) { result |= shiftKey }
        return result
    }

    var display: String {
        var text = ""
        if flags.contains(.control) { text += "⌃" }
        if flags.contains(.option) { text += "⌥" }
        if flags.contains(.shift) { text += "⇧" }
        if flags.contains(.command) { text += "⌘" }
        return text + KeyCombo.keyName(keyCode)
    }

    private static let specialKeys: [UInt16: String] = [
        UInt16(kVK_Escape): "Esc", UInt16(kVK_Delete): "⌫", UInt16(kVK_ForwardDelete): "⌦",
        UInt16(kVK_Return): "↩", UInt16(kVK_ANSI_KeypadEnter): "⌤", UInt16(kVK_Tab): "⇥",
        UInt16(kVK_Space): "Space", UInt16(kVK_LeftArrow): "←", UInt16(kVK_RightArrow): "→",
        UInt16(kVK_UpArrow): "↑", UInt16(kVK_DownArrow): "↓", UInt16(kVK_Home): "↖", UInt16(kVK_End): "↘",
        UInt16(kVK_PageUp): "⇞", UInt16(kVK_PageDown): "⇟",
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3", UInt16(kVK_F4): "F4",
        UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6", UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8",
        UInt16(kVK_F9): "F9", UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
    ]

    /// 현재 입력기가 한글이어도 ASCII 자판 기준 글자로 보여 준다.
    static func keyName(_ code: UInt16) -> String {
        if let special = specialKeys[code] { return special }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "#\(code)"
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "#\(code)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

enum ShortcutAction: String, CaseIterable {
    case toggleDrawing, toggleGhost, haloAnywhere
    case pen, highlighter, laser, line, arrow, rect, roundRect, circle, ellipse, shapeFill, text, number, eraser, hand, flashlight, halo
    case laserColor, laserEffect, laserGlow
    case color1, color2, color3, color4, color5, color6, color7, color8
    case pickColor, widthDown, widthUp, whiteboard, undo, redo, clear, clearAll, copy, save, settings, exit

    /// 저장 키(rawValue)는 예전 이름을 그대로 쓴다. toggleGhost = 그림 고정, flashlight = 스포트라이트, halo = 커서 링.
    static var sections: [(title: String, actions: [ShortcutAction])] {
        [
            (L("어디서나", "Anywhere"), [.toggleDrawing, .toggleGhost, .haloAnywhere]),
            (L("도구", "Tools"), [.pen, .highlighter, .laser, .line, .arrow, .rect, .roundRect, .circle, .ellipse, .shapeFill,
                                  .text, .number, .eraser, .hand, .flashlight, .halo]),
            (L("레이저 꾸미기", "Laser style"), [.laserColor, .laserEffect, .laserGlow]),
            (L("색", "Colors"), [.color1, .color2, .color3, .color4, .color5, .color6, .color7, .color8]),
            (L("편집", "Edit"), [.pickColor, .widthDown, .widthUp, .whiteboard, .undo, .redo, .clear, .clearAll, .copy, .save, .settings, .exit]),
        ]
    }

    /// 그리기 모드 밖에서도 동작하는 시스템 전역 단축키인가.
    var isGlobal: Bool { self == .toggleDrawing || self == .toggleGhost || self == .haloAnywhere }

    var tool: Tool? { Tool(rawValue: rawValue) }

    var colorIndex: Int? {
        guard rawValue.hasPrefix("color"), let n = Int(rawValue.dropFirst(5)) else { return nil }
        return n - 1
    }

    var title: String {
        switch self {
        case .toggleDrawing: return L("그리기 켜기/끄기", "Start/stop drawing")
        case .toggleGhost: return L("그림 고정 (그림 남기고 클릭 통과)", "Pin drawings (keep them, click through)")
        case .haloAnywhere: return L("커서 링 (그리기 꺼져 있어도)", "Cursor ring (even when not drawing)")
        case .pen: return L("펜", "Pen")
        case .highlighter: return L("형광펜 (Shift: 곧은 줄)", "Highlighter (Shift: straight)")
        case .laser: return L("레이저 (스르륵 사라지는 펜)", "Laser (ink that fades away)")
        case .line: return L("선", "Line")
        case .arrow: return L("화살표", "Arrow")
        case .rect: return L("사각형 (Shift: 정사각형)", "Rectangle (Shift: square)")
        case .roundRect: return L("둥근 사각형", "Rounded rectangle")
        case .circle: return L("원", "Circle")
        case .ellipse: return L("타원 (Shift: 원)", "Ellipse (Shift: circle)")
        case .shapeFill: return L("도형 채우기 바꾸기 (윤곽선 → 반투명 → 채움)", "Shape fill (outline → tinted → solid)")
        case .text: return L("텍스트", "Text")
        case .number: return L("번호 (누를 때마다 다음 숫자)", "Numbers (each click adds the next)")
        case .eraser: return L("지우개", "Eraser")
        case .hand: return L("이동", "Move")
        case .flashlight: return L("스포트라이트", "Spotlight")
        case .halo: return L("커서 링", "Cursor ring")
        case .laserColor: return L("레이저 색 다음으로", "Next laser color")
        case .laserEffect: return L("레이저 효과 다음으로", "Next laser effect")
        case .laserGlow: return L("레이저 네온 글로우", "Laser neon glow")
        case .color1, .color2, .color3, .color4, .color5, .color6, .color7, .color8:
            return L("색 \((colorIndex ?? 0) + 1)", "Color \((colorIndex ?? 0) + 1)")
        case .pickColor: return L("지금 색 바꾸기(색상 패널)", "Edit current color")
        case .widthDown: return L("굵기 줄이기", "Thinner")
        case .widthUp: return L("굵기 늘리기", "Thicker")
        case .whiteboard: return L("화이트보드", "Whiteboard")
        case .undo: return L("실행 취소", "Undo")
        case .redo: return L("다시 실행", "Redo")
        case .clear: return L("이 화면 지우기", "Clear this screen")
        case .clearAll: return L("모든 화면 지우기", "Clear all screens")
        case .settings: return L("설정 패널 열기", "Open settings")
        case .copy: return L("그림을 클립보드로 복사", "Copy drawing to clipboard")
        case .save: return L("그림을 PNG로 저장", "Save drawing as PNG")
        case .exit: return L("그리기 끝내기", "Stop drawing")
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .toggleDrawing: return KeyCombo(kVK_ANSI_D, [.control, .option])
        case .toggleGhost: return KeyCombo(kVK_ANSI_P, [.control, .option])
        case .haloAnywhere: return KeyCombo(kVK_ANSI_H, [.control, .option])
        case .pen: return KeyCombo(kVK_ANSI_P)
        case .highlighter: return KeyCombo(kVK_ANSI_M)
        case .laser: return KeyCombo(kVK_ANSI_V)
        case .line: return KeyCombo(kVK_ANSI_L)
        case .arrow: return KeyCombo(kVK_ANSI_A)
        case .rect: return KeyCombo(kVK_ANSI_R)
        case .roundRect: return KeyCombo(kVK_ANSI_R, .shift)
        case .circle: return KeyCombo(kVK_ANSI_O)
        case .ellipse: return KeyCombo(kVK_ANSI_O, .shift)
        case .shapeFill: return KeyCombo(kVK_ANSI_F, .shift)
        case .text: return KeyCombo(kVK_ANSI_T)
        case .number: return KeyCombo(kVK_ANSI_N)
        case .eraser: return KeyCombo(kVK_ANSI_E)
        case .hand: return KeyCombo(kVK_ANSI_H)
        case .flashlight: return KeyCombo(kVK_ANSI_F)
        case .halo: return KeyCombo(kVK_ANSI_C)
        case .laserColor: return KeyCombo(kVK_ANSI_V, .shift)
        case .laserEffect: return KeyCombo(kVK_ANSI_V, .option)
        case .laserGlow: return KeyCombo(kVK_ANSI_V, .control)
        case .color1: return KeyCombo(kVK_ANSI_1)
        case .color2: return KeyCombo(kVK_ANSI_2)
        case .color3: return KeyCombo(kVK_ANSI_3)
        case .color4: return KeyCombo(kVK_ANSI_4)
        case .color5: return KeyCombo(kVK_ANSI_5)
        case .color6: return KeyCombo(kVK_ANSI_6)
        case .color7: return KeyCombo(kVK_ANSI_7)
        case .color8: return KeyCombo(kVK_ANSI_8)
        case .pickColor: return KeyCombo(kVK_ANSI_I, .command)
        case .widthDown: return KeyCombo(kVK_ANSI_LeftBracket)
        case .widthUp: return KeyCombo(kVK_ANSI_RightBracket)
        case .whiteboard: return KeyCombo(kVK_ANSI_W)
        case .undo: return KeyCombo(kVK_ANSI_Z, .command)
        case .redo: return KeyCombo(kVK_ANSI_Z, [.command, .shift])
        case .clear: return KeyCombo(kVK_Delete, .command)
        case .clearAll: return KeyCombo(kVK_Delete, [.command, .shift])
        case .settings: return KeyCombo(kVK_ANSI_Comma, .command)
        case .copy: return KeyCombo(kVK_ANSI_C, .command)
        case .save: return KeyCombo(kVK_ANSI_S, .command)
        case .exit: return KeyCombo(kVK_Escape)
        }
    }
}

/// 사용자가 바꾼 단축키. 기본값과 다른 것만 저장하고, nil은 "끔"이다.
@MainActor
final class Shortcuts {
    static let shared = Shortcuts()
    static let didChange = Notification.Name("ScreenInkShortcutsDidChange")

    private static let defaultsKey = "shortcuts"
    private var overrides: [String: KeyCombo?]

    /// 설정 창에서 키를 녹화하는 동안 전역 단축키를 잠시 풀어 둔다. 안 그러면 녹화할 조합을 단축키가 먼저 가로챈다.
    var isRecording = false {
        didSet { if isRecording != oldValue { notify() } }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Shortcuts.defaultsKey),
           let decoded = try? JSONDecoder().decode([String: KeyCombo?].self, from: data) {
            overrides = decoded
        } else {
            overrides = [:]
        }
    }

    func combo(for action: ShortcutAction) -> KeyCombo? {
        if let override = overrides[action.rawValue] { return override }
        // 새로 생긴 동작의 기본 키를 사용자가 이미 다른 동작에 써 두었으면, 기본값은 비워 둔다.
        guard let fallback = action.defaultCombo,
              !overrides.contains(where: { $0.key != action.rawValue && $0.value == fallback }) else { return nil }
        return fallback
    }

    func display(for action: ShortcutAction) -> String {
        combo(for: action)?.display ?? L("없음", "None")
    }

    func isCustomized(_ action: ShortcutAction) -> Bool {
        overrides[action.rawValue] != nil
    }

    /// 조합을 지정한다. 다른 동작이 같은 조합을 쓰고 있었으면 그 동작은 비우고 돌려준다.
    @discardableResult
    func set(_ combo: KeyCombo?, for action: ShortcutAction) -> [ShortcutAction] {
        var displaced: [ShortcutAction] = []
        if let combo {
            for other in ShortcutAction.allCases where other != action && self.combo(for: other) == combo {
                overrides[other.rawValue] = .some(nil)
                displaced.append(other)
            }
        }
        if combo == action.defaultCombo {
            overrides.removeValue(forKey: action.rawValue)
        } else {
            overrides[action.rawValue] = .some(combo)
        }
        save()
        return displaced
    }

    func resetAll() {
        overrides = [:]
        save()
    }

    /// 그리기 중 키 입력에 해당하는 동작. 전역 단축키는 Carbon이 따로 처리하므로 제외한다.
    func action(for event: NSEvent) -> ShortcutAction? {
        let pressed = KeyCombo(event: event)
        return ShortcutAction.allCases.first { !$0.isGlobal && combo(for: $0) == pressed }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: Shortcuts.defaultsKey)
        }
        notify()
    }

    private func notify() {
        NotificationCenter.default.post(name: Shortcuts.didChange, object: nil)
    }
}
