import AppKit

// 시연 영상: 앱의 실제 CanvasView·ToolPanelView에 마우스 이벤트를 흉내 내 넣고, 프레임마다 렌더해 ffmpeg로 보낸다.
// 사용자 화면은 찍지 않는다. 배경의 예시 앱 창은 여기서 그린다.
// tools/make-demo.sh가 빌드해 한국어·영어 두 벌을 만든다. usage: make-demo <out.mp4> <AppIcon.icns>, 언어는 SCREENINK_LANG=ko|en
func hex(_ s: String) -> NSColor { NSColor(hex: s)! }
func ev(_ type: NSEvent.EventType, _ p: CGPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                       eventNumber: 0, clickCount: 1, pressure: 1)!
}

// 가상 시계: 레이저가 사라지는 속도는 systemUptime을 본다. 렌더가 실시간보다 느려도 영상 속 시간이 맞도록 프레임 번호로 시간을 준다.
nonisolated(unsafe) var virtualNow: TimeInterval = 1000
extension ProcessInfo { @objc dynamic var demoUptime: TimeInterval { virtualNow } }
// 실제 인스턴스 클래스(_NSSwiftProcessInfo)가 systemUptime을 따로 구현하므로 그 클래스의 구현을 바꾼다.
let demoMethod = class_getInstanceMethod(ProcessInfo.self, #selector(getter: ProcessInfo.demoUptime))!
for cls in [ProcessInfo.self, object_getClass(ProcessInfo.processInfo)!] {
    class_replaceMethod(cls, #selector(getter: ProcessInfo.systemUptime), method_getImplementation(demoMethod), method_getTypeEncoding(demoMethod))
}
if ProcessInfo.processInfo.systemUptime != 1000 { fatalError("systemUptime 가상 시계 교체 실패") }

MainActor.assumeIsolated {
    let outPath = CommandLine.arguments[1]
    let icon = NSImage(contentsOfFile: CommandLine.arguments[2])!
    let s = Settings.shared
    s.apply(PalettePreset.standard); s.flashlight = false; s.whiteboard = false; s.halo = false; s.shapeFill = .none
    s.tool = .pen; s.width = 6
    s.tool = .highlighter; s.width = 24
    s.tool = .arrow; s.width = 6
    s.laserGradient = "rainbow"; s.laserGlow = true; s.laserEffect = .stars; s.laserOpacity = 1
    s.fadeDelay = 0.45; s.fadeDuration = 0.5; s.flashlightRadius = 120
    s.tool = .pen; s.colorIndex = 0

    let W: CGFloat = 1280, H: CGFloat = 720
    let PW = 1920, PH = 1080
    let full = CGRect(x: 0, y: 0, width: W, height: H)
    func makeRep(_ w: Int, _ h: Int, _ size: CGSize) -> NSBitmapImageRep {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
        r.size = size
        return r
    }
    func text(_ str: String, _ p: CGPoint, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = hex("2C2C34")) {
        (str as NSString).draw(at: p, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }
    func textWidth(_ str: String, _ font: NSFont) -> CGFloat { (str as NSString).size(withAttributes: [.font: font]).width }

    // MARK: 배경(바탕화면 + 예시 앱 창). 한 번만 그린다.
    let bgRep = makeRep(PW, PH, full.size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bgRep)
    NSGradient(starting: hex("1F2440"), ending: hex("4B3B78"))!.draw(in: full, angle: 60)
    let win = CGRect(x: 160, y: 96, width: 1070, height: 590)
    let shadow = NSShadow(); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -10); shadow.shadowColor = NSColor(white: 0, alpha: 0.45)
    NSGraphicsContext.saveGraphicsState(); shadow.set()
    NSColor.white.setFill(); NSBezierPath(roundedRect: win, xRadius: 12, yRadius: 12).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: win, xRadius: 12, yRadius: 12).addClip()
    hex("F4F4F7").setFill(); CGRect(x: win.minX, y: win.minY, width: 200, height: win.height).fill()
    hex("ECECF0").setFill(); CGRect(x: win.minX, y: win.maxY - 38, width: win.width, height: 38).fill()
    for (i, c) in ["FF5F57", "FEBC2E", "28C840"].enumerated() {
        hex(c).setFill(); NSBezierPath(ovalIn: CGRect(x: win.minX + 16 + CGFloat(i) * 20, y: win.maxY - 25, width: 12, height: 12)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    let side = [L("프로젝트", "Projects"), L("릴리스", "Releases"), L("이슈", "Issues"), L("문서", "Docs"), L("설정", "Settings")]
    for (i, item) in side.enumerated() {
        let y = 598 - CGFloat(i) * 42
        if i == 1 { hex("E2E2EA").setFill(); NSBezierPath(roundedRect: CGRect(x: win.minX + 10, y: y - 7, width: 180, height: 32), xRadius: 7, yRadius: 7).fill() }
        text(item, CGPoint(x: win.minX + 26, y: y), 16, i == 1 ? .semibold : .regular, hex(i == 1 ? "1C1C22" : "6B6B78"))
    }
    let x0: CGFloat = 400
    text(L("릴리스 체크리스트", "Release checklist"), CGPoint(x: x0, y: 592), 30, .bold)
    text(L("v2.4.0 · 오늘 오후 3시 배포 예정", "v2.4.0 · ships today at 3 PM"), CGPoint(x: x0, y: 560), 15, .regular, hex("8A8A96"))
    let rows = [L("변경 사항 리뷰 끝내기", "Finish the code review"), L("스테이징에서 결제 흐름 확인", "Check checkout on staging"), L("릴리스 노트 공유", "Share the release notes")]
    let rowY: [CGFloat] = [495, 450, 405]
    for (i, line) in rows.enumerated() {
        hex("C8C8D2").setStroke()
        let box = NSBezierPath(roundedRect: CGRect(x: 410, y: rowY[i], width: 20, height: 20), xRadius: 5, yRadius: 5); box.lineWidth = 2; box.stroke()
        text(line, CGPoint(x: 444, y: rowY[i] - 1), 18)
    }
    hex("2F8CFF").setFill(); NSBezierPath(roundedRect: CGRect(x: x0, y: 300, width: 150, height: 48), xRadius: 10, yRadius: 10).fill()
    let deploy = L("배포하기", "Deploy"), cancel = L("취소", "Cancel")
    text(deploy, CGPoint(x: x0 + 75 - textWidth(deploy, .systemFont(ofSize: 18, weight: .semibold)) / 2, y: 312), 18, .semibold, .white)
    hex("EDEDF2").setFill(); NSBezierPath(roundedRect: CGRect(x: 565, y: 300, width: 100, height: 48), xRadius: 10, yRadius: 10).fill()
    text(cancel, CGPoint(x: 615 - textWidth(cancel, .systemFont(ofSize: 18, weight: .medium)) / 2, y: 312), 18, .medium, hex("3A3A44"))
    hex("F6F6F9").setFill(); NSBezierPath(roundedRect: CGRect(x: 800, y: 300, width: 390, height: 270), xRadius: 12, yRadius: 12).fill()
    text(L("이번 주 오류 수", "Errors this week"), CGPoint(x: 824, y: 530), 16, .semibold)
    let bars: [CGFloat] = [60, 95, 160, 70, 40]
    let days = [L("월", "Mon"), L("화", "Tue"), L("수", "Wed"), L("목", "Thu"), L("금", "Fri")]
    for (i, h) in bars.enumerated() {
        let x = 846 + CGFloat(i) * 68
        hex(i == 2 ? "FF6B6B" : "9DB4FF").setFill()
        NSBezierPath(roundedRect: CGRect(x: x, y: 340, width: 38, height: h), xRadius: 6, yRadius: 6).fill()
        let w = textWidth(days[i], .systemFont(ofSize: 13))
        text(days[i], CGPoint(x: x + 19 - w / 2, y: 316), 13, .regular, hex("8A8A96"))
    }
    NSGraphicsContext.restoreGraphicsState()
    let barTop = { (i: Int) in CGPoint(x: 846 + CGFloat(i) * 68 + 19, y: 340 + bars[i]) }

    // MARK: 실제 앱 뷰
    let canvas = CanvasView(frame: full)
    canvas.showsDrawings = true
    let panel = ToolPanelView(controller: AppController())
    let panelSize = panel.bounds.size
    let panelRect = CGRect(x: 34, y: ((H - panelSize.height) / 2).rounded(), width: panelSize.width, height: panelSize.height)
    let canvasRep = makeRep(PW, PH, full.size)
    let panelRep = makeRep(Int(panelSize.width * 1.5), Int(panelSize.height * 1.5), panelSize)
    let out = makeRep(PW, PH, full.size)
    let outCtx = NSGraphicsContext(bitmapImageRep: out)!

    // MARK: 장면 상태
    var cursor = CGPoint(x: 700, y: 200)
    var laserDot: NSImage?
    var showCursor = false
    var showCanvas = false
    var panelAlpha: CGFloat = 0
    var card: (title: String, sub: String, key: String)? = (title: "ScreenInk", sub: L("어떤 화면 위에도 바로 그리기", "Draw on top of anything on your Mac"), key: "")
    var cardAlpha: CGFloat = 1
    var capKey = "", capText = ""
    var capStart = 0

    // 앱 스토어 미리보기 규격(1920×1080, 30fps, H.264, 스테레오 AAC)에 맞춰 무음 오디오 트랙을 붙인다.
    let ff = Process()
    ff.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    ff.arguments = ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "\(PW)x\(PH)", "-r", "30", "-i", "-", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
                    "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-c:a", "aac", "-b:a", "256k", "-shortest", "-movflags", "+faststart", outPath]
    let pipe = Pipe()
    ff.standardInput = pipe
    try! ff.run()

    let fps = 30.0
    var frameIndex = 0

    func drawCursor(at c: CGPoint) {
        // 레이저는 앱과 같은 점 커서(laserDot), 나머지는 십자 커서(흰 테두리 + 검은 선)
        if let image = laserDot {
            image.draw(in: CGRect(x: c.x - image.size.width / 2, y: c.y - image.size.height / 2, width: image.size.width, height: image.size.height))
            return
        }
        for (color, w) in [(NSColor.white, CGFloat(4)), (NSColor.black, CGFloat(1.6))] {
            let p = NSBezierPath()
            p.move(to: CGPoint(x: c.x - 10, y: c.y)); p.line(to: CGPoint(x: c.x + 10, y: c.y))
            p.move(to: CGPoint(x: c.x, y: c.y - 10)); p.line(to: CGPoint(x: c.x, y: c.y + 10))
            p.lineWidth = w; p.lineCapStyle = .round; color.setStroke(); p.stroke()
        }
    }
    func chip(_ key: String, at p: CGPoint, height: CGFloat, alpha: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 22, weight: .bold)
        let w = textWidth(key, font) + 22
        NSColor(white: 1, alpha: 0.95 * alpha).setFill()
        NSBezierPath(roundedRect: CGRect(x: p.x, y: p.y, width: w, height: height), xRadius: 8, yRadius: 8).fill()
        (key as NSString).draw(at: CGPoint(x: p.x + 11, y: p.y + (height - 27) / 2),
                               withAttributes: [.font: font, .foregroundColor: NSColor(white: 0.1, alpha: alpha)])
        return w
    }
    func drawCaption() {
        guard !capText.isEmpty else { return }
        let a = CGFloat(min(1, Double(frameIndex - capStart) / 7))
        let font = NSFont.systemFont(ofSize: 24, weight: .semibold)
        let keyFont = NSFont.systemFont(ofSize: 22, weight: .bold)
        let keyW = capKey.isEmpty ? 0 : textWidth(capKey, keyFont) + 22 + 14
        let tw = textWidth(capText, font)
        let boxW = keyW + tw + 44, boxH: CGFloat = 54
        let box = CGRect(x: ((W - boxW) / 2).rounded(), y: 22 + (1 - a) * 8, width: boxW, height: boxH)
        NSColor(white: 0.07, alpha: 0.85 * a).setFill()
        NSBezierPath(roundedRect: box, xRadius: 14, yRadius: 14).fill()
        var x = box.minX + 22
        if !capKey.isEmpty { x += chip(capKey, at: CGPoint(x: x, y: box.minY + 10), height: boxH - 20, alpha: a) + 14 }
        (capText as NSString).draw(at: CGPoint(x: x, y: box.minY + (boxH - 30) / 2),
                                   withAttributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: a)])
    }
    func drawCard() {
        guard let card, cardAlpha > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setAlpha(cardAlpha)
        NSGraphicsContext.current?.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
        NSGradient(starting: hex("181C33"), ending: hex("3D2F66"))!.draw(in: full, angle: 60)
        icon.draw(in: CGRect(x: W / 2 - 80, y: 380, width: 160, height: 160))
        let tf = NSFont.systemFont(ofSize: 64, weight: .bold)
        text(card.title, CGPoint(x: (W - textWidth(card.title, tf)) / 2, y: 280), 64, .bold, .white)
        let sf = NSFont.systemFont(ofSize: 26, weight: .medium)
        text(card.sub, CGPoint(x: (W - textWidth(card.sub, sf)) / 2, y: 232), 26, .medium, NSColor(white: 1, alpha: 0.78))
        if !card.key.isEmpty {
            let kf = NSFont.systemFont(ofSize: 22, weight: .bold)
            let w = textWidth(card.key, kf) + 22
            _ = chip(card.key, at: CGPoint(x: (W - w) / 2, y: 160), height: 40, alpha: 1)
        }
        NSGraphicsContext.current?.cgContext.endTransparencyLayer()
        NSGraphicsContext.restoreGraphicsState()
    }

    func frame() {
                canvas.advanceFading()
        if showCanvas {
            memset(canvasRep.bitmapData!, 0, PW * PH * 4)
            canvas.cacheDisplay(in: canvas.bounds, to: canvasRep)
        }
        if panelAlpha > 0 {
            memset(panelRep.bitmapData!, 0, panelRep.bytesPerRow * panelRep.pixelsHigh)
            panel.cacheDisplay(in: panel.bounds, to: panelRep)
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = outCtx
        bgRep.draw(in: full)
        if showCanvas {
            canvasRep.draw(in: full, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        }
        if panelAlpha > 0 {
            NSGraphicsContext.saveGraphicsState()
            let ps = NSShadow(); ps.shadowBlurRadius = 16; ps.shadowOffset = NSSize(width: 0, height: -4); ps.shadowColor = NSColor(white: 0, alpha: 0.5 * panelAlpha); ps.set()
            NSColor(white: 0.17, alpha: 0.94 * panelAlpha).setFill(); NSBezierPath(roundedRect: panelRect, xRadius: 14, yRadius: 14).fill()
            NSGraphicsContext.restoreGraphicsState()
            panelRep.draw(in: panelRect, from: .zero, operation: .sourceOver, fraction: panelAlpha, respectFlipped: false, hints: nil)
        }
        if showCursor { drawCursor(at: cursor) }
        drawCaption()
        drawCard()
        outCtx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
                pipe.fileHandleForWriting.write(Data(bytesNoCopy: out.bitmapData!, count: PW * PH * 4, deallocator: .none))
        frameIndex += 1
        virtualNow += 1 / fps
    }
    func hold(_ secs: Double) { for _ in 0..<Int(secs * fps) { frame() } }
    func ease(_ t: Double) -> Double { t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2 }
    func moveCursor(to p: CGPoint, _ secs: Double) {
        let a = cursor, n = max(1, Int(secs * fps))
        for f in 1...n {
            let t = CGFloat(ease(Double(f) / Double(n)))
            cursor = CGPoint(x: a.x + (p.x - a.x) * t, y: a.y + (p.y - a.y) * t)
            canvas.mouse = cursor
            frame()
        }
    }
    func caption(_ key: String, _ str: String) { capKey = key; capText = str; capStart = frameIndex }
    @MainActor func key(_ a: ShortcutAction) -> String { Shortcuts.shared.display(for: a) }
    func drag(_ pts: [CGPoint], _ secs: Double, flags: NSEvent.ModifierFlags = [], right: Bool = false, approach: Double = 0.3) {
        moveCursor(to: pts[0], approach)
        if right { canvas.rightMouseDown(with: ev(.rightMouseDown, pts[0])) } else { canvas.mouseDown(with: ev(.leftMouseDown, pts[0])) }
        let n = max(1, Int(secs * fps))
        var idx = 1
        for f in 1...n {
            let until = Int((Double(f) / Double(n)) * Double(pts.count - 1))
            let base = virtualNow, count = max(1, until - idx + 1), first = idx
            while idx <= until {
                virtualNow = base + Double(idx - first) / Double(count) / fps
                let p = pts[idx]
                if right { canvas.rightMouseDragged(with: ev(.rightMouseDragged, p)) } else { canvas.mouseDragged(with: ev(.leftMouseDragged, p, flags)) }
                cursor = p
                idx += 1
            }
            virtualNow = base
            frame()
        }
        if right { canvas.rightMouseUp(with: ev(.rightMouseUp, pts.last!)) } else { canvas.mouseUp(with: ev(.leftMouseUp, pts.last!, flags)) }
    }
    func click(_ p: CGPoint, _ approach: Double = 0.35) {
        moveCursor(to: p, approach)
        canvas.mouseDown(with: ev(.leftMouseDown, p)); canvas.mouseUp(with: ev(.leftMouseUp, p))
        frame()
    }
    func typeText(_ str: String, at origin: CGPoint, size: CGFloat, color: NSColor) {
        let base = canvas.items
        for i in 1...str.count {
            canvas.replaceItems(base + [Item(shape: .text(String(str.prefix(i)), origin: origin, size: size), color: color, width: 6)])
            frame(); frame()
        }
    }
    func loop(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, turns: CGFloat = 1.12, start: CGFloat = 0.4, n: Int = 70) -> [CGPoint] {
        (0...n).map { i in
            let a = start + CGFloat(i) / CGFloat(n) * turns * 2 * .pi
            let wobble = 1 + 0.04 * sin(CGFloat(i) / 5)
            return CGPoint(x: c.x + rx * wobble * cos(a), y: c.y + ry * wobble * sin(a))
        }
    }
    func line(_ a: CGPoint, _ b: CGPoint, n: Int = 40) -> [CGPoint] {
        (0...n).map { i in let t = CGFloat(i) / CGFloat(n); return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    }
    func curve(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint, n: Int = 50) -> [CGPoint] {
        (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n), u = 1 - t
            let x = u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p3.x
            let y = u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p3.y
            return CGPoint(x: x, y: y)
        }
    }
    func fadeCard(to target: CGFloat, _ secs: Double) {
        let a = cardAlpha, n = max(1, Int(secs * fps))
        for f in 1...n { cardAlpha = a + (target - a) * CGFloat(ease(Double(f) / Double(n))); frame() }
    }

    // MARK: 장면
    // 0. 제목
    hold(1.6)
    fadeCard(to: 0, 0.5)
    card = nil

    // 1. 그리기 켜기
    caption(key(.toggleDrawing), L("어디서나 눌러서 그리기 시작", "Start drawing from any app"))
    hold(0.5)
    showCanvas = true; canvas.drawingActive = true; s.halo = true; showCursor = true
    canvas.mouse = cursor
    for f in 1...8 { panelAlpha = CGFloat(f) / 8; frame() }
    hold(0.5)

    // 2. 펜 + ⌥ 화살촉
    s.tool = .pen; s.colorIndex = 0
    caption(key(.pen), L("펜 · 바로 동그라미", "Pen · circle what matters"))
    drag(loop(CGPoint(x: 422, y: 569), 34, 17), 0.8, approach: 0.4)
    hold(0.3)
    caption("⌥", L("떼는 순간 ⌥를 누르고 있으면 화살표", "Hold ⌥ as you let go to add an arrowhead"))
    drag(curve(CGPoint(x: 1150, y: 640), CGPoint(x: 1120, y: 560), CGPoint(x: 1060, y: 520), CGPoint(x: barTop(2).x + 26, y: barTop(2).y + 8)), 0.7, flags: .option, approach: 0.45)
    hold(0.6)

    // 3. 형광펜
    s.tool = .highlighter; s.colorIndex = 2
    caption(key(.highlighter), L("형광펜 · 글 위에 칠하기", "Highlighter · mark up text"))
    drag(line(CGPoint(x: 440, y: 459), CGPoint(x: 680, y: 459)).enumerated().map { CGPoint(x: $1.x, y: $1.y + sin(CGFloat($0) / 6)) }, 0.6, approach: 0.45)
    hold(0.6)

    // 4. 번호
    s.tool = .number; s.colorIndex = 4
    caption(key(.number), L("번호 · 누를 때마다 1, 2, 3", "Numbers · 1, 2, 3 as you click"))
    for y in rowY { click(CGPoint(x: 420, y: y + 10), 0.3); hold(0.1) }
    hold(0.4)

    // 5. 도형 + 글자
    s.tool = .roundRect; s.colorIndex = 0
    caption(key(.arrow), L("도형 · 사각형, 화살표, 원", "Shapes · boxes, arrows, circles"))
    drag(line(CGPoint(x: 390, y: 290), CGPoint(x: 561, y: 358), n: 24), 0.45, approach: 0.4)
    hold(0.15)
    s.tool = .arrow
    drag(line(CGPoint(x: 700, y: 205), CGPoint(x: 572, y: 290), n: 24), 0.4, approach: 0.35)
    hold(0.15)
    s.tool = .text
    caption(key(.text), L("텍스트 · 누른 자리에 바로 쓰기", "Text · type where you click"))
    moveCursor(to: CGPoint(x: 708, y: 192), 0.25)
    typeText(L("여기 누르면 배포!", "Click here to ship!"), at: CGPoint(x: 710, y: 180), size: 26, color: s.palette[0])
    hold(0.6)

    // 6. 오른쪽 버튼으로 지우기
    s.tool = .pen
    caption("", L("오른쪽 버튼으로 끌면 지우기", "Right-drag to erase, whatever the tool"))
    drag(line(CGPoint(x: 470, y: 470), CGPoint(x: 700, y: 448), n: 30).enumerated().map { CGPoint(x: $1.x, y: $1.y + 14 * sin(CGFloat($0) / 2.2)) }, 0.6, right: true, approach: 0.4)
    hold(0.5)

    // 7. 레이저
    s.tool = .laser; s.colorIndex = 0
    laserDot = CanvasView.laserCursor(CanvasView.laserStartColor).image
    caption(key(.laser), L("레이저 · 가리키고 나면 사라져", "Laser · fades right after you point"))
    let tops = (0..<5).map { barTop($0) }
    drag(curve(CGPoint(x: 830, y: tops[0].y + 18), CGPoint(x: 900, y: tops[1].y + 70), CGPoint(x: 1000, y: tops[2].y + 60), CGPoint(x: 1170, y: tops[4].y + 30), n: 90), 1.0, approach: 0.45)
    hold(0.25)
    drag(loop(CGPoint(x: tops[2].x, y: tops[2].y - 10), 34, 26, turns: 1.15, n: 60), 0.7, approach: 0.3)
    hold(1.0)

    // 8. 스포트라이트
    s.tool = .pen
    laserDot = nil
    caption(key(.flashlight), L("스포트라이트 · 커서 둘레만 밝게", "Spotlight · light only around the cursor"))
    s.flashlight = true
    canvas.mouse = cursor; frame()
    moveCursor(to: CGPoint(x: 520, y: 470), 0.8)
    moveCursor(to: CGPoint(x: 490, y: 325), 0.6)
    moveCursor(to: CGPoint(x: tops[2].x, y: tops[2].y - 40), 0.7)
    hold(0.3)
    s.flashlight = false

    // 9. 화이트보드
    canvas.replaceItems([])
    s.whiteboard = true
    caption(key(.whiteboard), L("화이트보드 · 빈 종이에 바로 설명", "Whiteboard · a blank page in one key"))
    s.colorIndex = 7; s.tool = .roundRect
    drag(line(CGPoint(x: 330, y: 330), CGPoint(x: 520, y: 440), n: 20), 0.35, approach: 0.35)
    s.tool = .arrow; s.colorIndex = 4
    drag(line(CGPoint(x: 535, y: 385), CGPoint(x: 735, y: 385), n: 20), 0.3, approach: 0.25)
    s.tool = .roundRect; s.colorIndex = 7
    drag(line(CGPoint(x: 750, y: 330), CGPoint(x: 940, y: 440), n: 20), 0.35, approach: 0.25)
    let dark = s.palette[7], blue = s.palette[4]
    typeText(L("앱", "App"), at: CGPoint(x: 425 - (L10n.isKorean ? 14 : 24), y: 368), size: 30, color: dark)
    typeText(L("서버", "API"), at: CGPoint(x: 845 - (L10n.isKorean ? 30 : 24), y: 368), size: 30, color: dark)
    typeText(L("토큰", "token"), at: CGPoint(x: 600, y: 395), size: 22, color: blue)
    hold(0.6)

    // 10. 끝내기
    caption(key(.exit), L("끝내면 원래 화면으로", "Esc and you're back"))
    hold(0.5)
    s.whiteboard = false; s.halo = false
    canvas.replaceItems([]); showCanvas = false; showCursor = false
    for f in 1...8 { panelAlpha = 1 - CGFloat(f) / 8; frame() }
    hold(0.4)
    capText = ""
    card = (title: "ScreenInk", sub: L("메뉴 막대에서 바로 꺼내 쓰는 화면 펜", "A screen pen in your menu bar"), key: key(.toggleDrawing))
    cardAlpha = 0
    fadeCard(to: 1, 0.5)
    hold(1.8)

    try? pipe.fileHandleForWriting.close()
    ff.waitUntilExit()
        print("frames=\(frameIndex) seconds=\(Double(frameIndex) / fps) ffmpeg=\(ff.terminationStatus)")
}
