import AppKit

// ScreenInk 앱 아이콘을 벡터로 그려 AppIcon.iconset을 만든다. tools/make-icon.sh가 실행한다.
// 사용법: make-icon <iconset 디렉토리> [미리보기 png 경로]

func srgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func render(_ pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    defer { NSGraphicsContext.restoreGraphicsState() }

    let s = CGFloat(pixels)
    let small = pixels <= 32
    // macOS 아이콘 격자: 1024 캔버스에 824 몸체.
    let body = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
    let radius = body.width * 0.225
    let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

    if !small {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = s * 0.025
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
        shadow.set()
        NSColor.black.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // 배경: 코럴 → 핑크 → 바이올렛 대각선 그라데이션.
    let background = NSGradient(colors: [srgb(0xFF8A5B), srgb(0xFF4F8B), srgb(0x7B5CFF)],
                                atLocations: [0, 0.48, 1], colorSpace: .sRGB)!
    background.draw(in: shape, angle: -50)

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    // 위쪽 은은한 광택.
    let gloss = NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
    gloss.draw(fromCenter: CGPoint(x: body.minX + body.width * 0.3, y: body.maxY),
               radius: 0, toCenter: CGPoint(x: body.minX + body.width * 0.3, y: body.maxY), radius: body.width * 0.8,
               options: [])
    NSGraphicsContext.restoreGraphicsState()

    // 화면을 뜻하는 얇은 테두리.
    if !small {
        let screen = body.insetBy(dx: body.width * 0.13, dy: body.height * 0.17)
        let frame = NSBezierPath(roundedRect: screen, xRadius: body.width * 0.05, yRadius: body.width * 0.05)
        frame.lineWidth = body.width * 0.022
        NSColor.white.withAlphaComponent(0.32).setStroke()
        frame.stroke()
    }

    // 화살표 획 마크.
    let markBox = body.insetBy(dx: body.width * 0.02, dy: body.height * 0.02)
    NSGraphicsContext.saveGraphicsState()
    if !small {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(srgbRed: 0.25, green: 0.05, blue: 0.35, alpha: 0.35)
        shadow.shadowBlurRadius = s * 0.02
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.set()
    }
    // 그림자를 획·화살촉 합친 모양에 한 번만 드리우도록 투명 레이어로 묶는다.
    let cg = NSGraphicsContext.current!.cgContext
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    LogoMark.draw(in: markBox, color: .white)
    cg.endTransparencyLayer()
    NSGraphicsContext.restoreGraphicsState()

    // 획 시작점의 노란 잉크 방울.
    let dotRadius = body.width * 0.062
    let start = CGPoint(x: markBox.minX + markBox.width * 0.17, y: markBox.minY + markBox.height * 0.30)
    srgb(0xFFD23F).setFill()
    NSBezierPath(ovalIn: CGRect(x: start.x - dotRadius, y: start.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)).fill()

    return rep
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: make-icon <AppIcon.iconset> [preview.png]")
    exit(2)
}
let iconset = URL(fileURLWithPath: args[1])
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let png = render(base * scale).representation(using: .png, properties: [:])!
        try png.write(to: iconset.appendingPathComponent(name))
    }
}
if args.count >= 3 {
    try render(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
}
print("wrote \(iconset.path)")
