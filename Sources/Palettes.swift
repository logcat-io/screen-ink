import AppKit

extension NSColor {
    /// "RRGGBB" 또는 "RRGGBBAA".
    convenience init?(hex: String) {
        let text = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else { return nil }
        let rgba = text.count == 6 ? (value << 8) | 0xFF : value
        self.init(srgbRed: CGFloat((rgba >> 24) & 0xFF) / 255, green: CGFloat((rgba >> 16) & 0xFF) / 255,
                  blue: CGFloat((rgba >> 8) & 0xFF) / 255, alpha: CGFloat(rgba & 0xFF) / 255)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? .black
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        let rgb = String(format: "%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
        return c.alphaComponent < 0.999 ? rgb + String(format: "%02X", byte(c.alphaComponent)) : rgb
    }
}

/// 미리 골라 둔 8색 팔레트. 순서대로 숫자 키 1–8에 붙는다.
struct PalettePreset {
    let name: String
    let note: String
    let hexes: [String]

    var colors: [NSColor] { hexes.compactMap(NSColor.init(hex:)) }

    /// 칸 순서는 모두 빨강·주황·노랑·초록·파랑·보라·밝은색·어두운색(형광펜·모노만 예외)이라 숫자 키가 팔레트를 바꿔도 같은 느낌이다.
    static let all: [PalettePreset] = [
        PalettePreset(name: L("스튜디오", "Studio"), note: L("기본. 밝은 화면·어두운 화면 어디서나 또렷한 색", "Default. Clear on light and dark screens"),
                      hexes: ["FF4D4F", "FF9F1A", "FFD43B", "2FCF6F", "2F8CFF", "8B5CF6", "FFFFFF", "1C1C1E"]),
        PalettePreset(name: L("에디토리얼", "Editorial"), note: L("채도를 눌러 문서·슬라이드에 어울리는 차분한 색", "Muted colors that suit documents and slides"),
                      hexes: ["D9483B", "E8912D", "E9C46A", "2A9D72", "2E6FBA", "6D5BA8", "F5F1E8", "22223B"]),
        PalettePreset(name: L("파스텔", "Pastel"), note: L("부드럽고 밝은 톤, 어두운 화면용", "Soft, light tones for dark screens"),
                      hexes: ["FF8FA3", "FFB38A", "FFE38A", "9DE3B0", "8EC5FF", "C3A6FF", "FFFFFF", "3A3A48"]),
        PalettePreset(name: L("네온", "Neon"), note: L("발표·녹화에서 눈에 띄게", "Stands out in talks and recordings"),
                      hexes: ["FF2D75", "FF9F1C", "E8FF3A", "2BFF88", "19E3FF", "B04BFF", "FFFFFF", "0A0A0F"]),
        PalettePreset(name: L("모카", "Mocha"), note: L("Catppuccin Mocha 계열", "Catppuccin Mocha tones"),
                      hexes: ["F38BA8", "FAB387", "F9E2AF", "A6E3A1", "89B4FA", "CBA6F7", "CDD6F4", "1E1E2E"]),
        PalettePreset(name: L("노르딕", "Nordic"), note: L("Nord 계열의 차분한 색", "Calm Nord tones"),
                      hexes: ["BF616A", "D08770", "EBCB8B", "A3BE8C", "88C0D0", "B48EAD", "ECEFF4", "2E3440"]),
        PalettePreset(name: L("형광펜", "Highlighter"), note: L("반투명이라 글자 위에 덧칠하기 좋음", "Translucent, made for marking text"),
                      hexes: ["FFE45C80", "9BF06A80", "FF8AC880", "6CD4FF80", "FFB35C80", "C4A5FF80", "E5484D", "1F1F24"]),
        PalettePreset(name: L("모노", "Mono"), note: L("흑백에 빨강·파랑 포인트", "Black and white with red and blue accents"),
                      hexes: ["FF3B30", "FFFFFF", "D1D1D6", "8E8E93", "48484A", "1C1C1E", "000000", "0A84FF"]),
    ]

    static let standard = all[0]

    /// 0.9.x까지의 기본 팔레트. 그대로 쓰고 있었다면 새 기본으로 바꿔 준다(직접 고친 칸이 있으면 손대지 않는다).
    static let legacyStandard = ["FF3B30", "FF9500", "FFD60A", "34C759", "0A84FF", "AF52DE", "FFFFFF", "000000"]

    static func upgraded(_ saved: [NSColor]) -> [NSColor] {
        saved.map(\.hexString) == legacyStandard ? standard.colors : saved
    }

    func matches(_ colors: [NSColor]) -> Bool {
        colors.map(\.hexString) == self.colors.map(\.hexString)
    }

    /// 팔레트 미리보기 이미지(메뉴 항목용).
    func swatchImage(dot: CGFloat = 12, gap: CGFloat = 3) -> NSImage {
        let list = colors
        let size = NSSize(width: CGFloat(list.count) * (dot + gap) - gap, height: dot)
        return NSImage(size: size, flipped: false) { _ in
            for (i, color) in list.enumerated() {
                let rect = CGRect(x: CGFloat(i) * (dot + gap), y: 0, width: dot, height: dot)
                PalettePreset.drawDot(color, in: rect)
            }
            return true
        }
    }

    /// 반투명 색도 보이도록 체크무늬 위에 원을 그리고 가는 테두리를 두른다.
    static func drawDot(_ color: NSColor, in rect: CGRect) {
        let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
        if color.alphaComponent < 0.999 {
            NSGraphicsContext.saveGraphicsState()
            circle.addClip()
            NSColor.white.setFill()
            rect.fill()
            NSColor(white: 0.75, alpha: 1).setFill()
            let cell = max(2, rect.width / 4)
            var y = rect.minY
            var row = 0
            while y < rect.maxY {
                var x = rect.minX + (row.isMultiple(of: 2) ? 0 : cell)
                while x < rect.maxX {
                    CGRect(x: x, y: y, width: cell, height: cell).fill()
                    x += cell * 2
                }
                y += cell
                row += 1
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        color.setFill()
        circle.fill()
        NSColor(white: 0.5, alpha: 0.5).setStroke()
        circle.lineWidth = 1
        circle.stroke()
    }
}
