import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class AppController: NSObject, NSApplicationDelegate, CanvasHost {
    private var statusItem: NSStatusItem!
    private var overlays: [OverlayWindow] = []
    private var panel: ToolPanel!
    private var timer: Timer?
    private var previousApp: NSRunningApplication?
    private(set) var drawing = false
    /// 고스트 모드에서 fn을 누르고 있는 동안만 true. 그동안 클릭 통과를 끄고 그림을 받는다.
    private var fnDrawing = false

    private var settings: Settings { .shared }

    // MARK: - 시작

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        panel = ToolPanel(controller: self)
        syncScreens()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        HotKeyCenter.shared.register(keyCode: kVK_ANSI_D, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggleDrawing()
        }
        HotKeyCenter.shared.register(keyCode: kVK_ANSI_G, modifiers: controlKey | optionKey) { [weak self] in
            self?.toggleGhost()
        }

        let timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--demo") { overlays.forEach { $0.canvas.loadDemo() } }
        if args.contains("--start") { startDrawing() } else { updateVisibility() }
    }

    @objc private func screensChanged() {
        syncScreens()
        updateVisibility()
    }

    private func syncScreens() {
        var next: [OverlayWindow] = []
        for screen in NSScreen.screens {
            if let existing = overlays.first(where: { $0.displayID == screen.displayID }) {
                existing.setFrame(screen.frame, display: true)
                next.append(existing)
            } else {
                let window = OverlayWindow(screen: screen)
                window.canvas.host = self
                next.append(window)
            }
        }
        for window in overlays where !next.contains(window) { window.orderOut(nil) }
        overlays = next
    }

    // MARK: - 모드 전환

    @objc func toggleDrawing() {
        drawing ? exitDrawing() : startDrawing()
    }

    func startDrawing() {
        guard !drawing else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
        drawing = true
        fnDrawing = false
        updateVisibility()
        NSApp.activate(ignoringOtherApps: true)
        if let window = overlayUnderMouse() ?? overlays.first {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(window.canvas)
        }
    }

    func exitDrawing() { exitDrawing(restoreFocus: true) }

    private func exitDrawing(restoreFocus: Bool) {
        guard drawing else { return }
        overlays.forEach { $0.canvas.commitText() }
        drawing = false
        updateVisibility()
        if restoreFocus, let app = previousApp, !app.isTerminated { app.activate(options: []) }
        previousApp = nil
    }

    @objc func toggleGhost() {
        settings.ghost.toggle()
        updateVisibility()
    }

    private func updateVisibility() {
        let show = drawing || settings.ghost
        let interactive = drawing || fnDrawing
        for window in overlays {
            window.ignoresMouseEvents = !interactive
            window.canvas.drawingActive = interactive
            if show {
                if !window.isVisible { window.orderFrontRegardless() }
            } else {
                window.orderOut(nil)
            }
        }
        if drawing { panel.show(near: screenUnderMouse()) } else { panel.orderOut(nil) }
        updateStatusIcon()
    }

    @objc private func tick() {
        let location = NSEvent.mouseLocation
        for window in overlays where window.isVisible {
            window.canvas.mouse = NSMouseInRect(location, window.frame, false) ? window.convertPoint(fromScreen: location) : nil
        }
        guard !drawing, settings.ghost else {
            if fnDrawing {
                fnDrawing = false
                updateVisibility()
            }
            return
        }
        let fn = NSEvent.modifierFlags.contains(.function)
        // 그리는 도중 fn을 먼저 떼도 획이 끊기지 않게, 버튼을 놓은 뒤에만 클릭 통과로 돌아간다.
        if fn != fnDrawing, fn || NSEvent.pressedMouseButtons == 0 {
            fnDrawing = fn
            updateVisibility()
        }
    }

    // MARK: - CanvasHost

    func canvasWantsKey(_ canvas: CanvasView) {
        guard drawing, let window = canvas.window else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    private var activeCanvas: CanvasView? {
        (overlays.first { $0.isKeyWindow } ?? overlayUnderMouse())?.canvas
    }

    func undoActive() { activeCanvas?.undo() }
    func clearActive() { activeCanvas?.clearAll() }

    private func overlayUnderMouse() -> OverlayWindow? {
        let location = NSEvent.mouseLocation
        return overlays.first { NSMouseInRect(location, $0.frame, false) }
    }

    private func screenUnderMouse() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) }
    }

    // MARK: - 메뉴

    private func setupMainMenu() {
        // 액세서리 앱이라 메뉴 막대에는 안 보이지만, 텍스트 입력 중 ⌘C/⌘V 같은 키 조합을 살려 둔다.
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "ScreenInk 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        let name = drawing ? "pencil.tip.crop.circle.fill" : (settings.ghost ? "pencil.tip.crop.circle" : "scribble.variable")
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "ScreenInk")
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    /// 왼쪽 클릭은 그리기 토글, 오른쪽·⌃·⌥ 클릭은 메뉴.
    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
        if wantsMenu {
            statusItem.menu = buildMenu()
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            toggleDrawing()
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, checked: Bool = false, key: String = "",
                  mods: NSEvent.ModifierFlags = []) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.keyEquivalentModifierMask = mods
            entry.target = self
            entry.state = checked ? .on : .off
            menu.addItem(entry)
        }
        item(drawing ? "그리기 끝내기" : "그리기 시작", #selector(toggleDrawing), key: "d", mods: [.control, .option])
        item("고스트 모드 (그림 유지 · 클릭 통과 · fn으로 그리기)", #selector(toggleGhost),
             checked: settings.ghost, key: "g", mods: [.control, .option])
        menu.addItem(.separator())
        item("화이트보드", #selector(toggleWhiteboard), checked: settings.whiteboard)
        item("손전등", #selector(toggleFlashlight), checked: settings.flashlight)
        item("커서 헤일로", #selector(toggleHalo), checked: settings.halo)
        menu.addItem(.separator())
        item("모든 화면 지우기", #selector(clearAllScreens))
        item("그림을 데스크톱에 PNG로 저장", #selector(saveAllScreens))
        menu.addItem(.separator())
        item("단축키 보기", #selector(showHelp))
        item("로그인 시 자동 실행", #selector(toggleLoginItem), checked: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        item("종료", #selector(quit))
        return menu
    }

    @objc private func toggleWhiteboard() { settings.whiteboard.toggle() }
    @objc private func toggleFlashlight() { settings.flashlight.toggle() }
    @objc private func toggleHalo() { settings.halo.toggle() }
    @objc private func clearAllScreens() { overlays.forEach { $0.canvas.clearAll() } }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func saveAllScreens() {
        let saved = overlays.filter { !$0.canvas.items.isEmpty }.compactMap { $0.canvas.saveSnapshot() }
        if saved.isEmpty { NSSound.beep() }
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            showAlert("로그인 항목을 바꾸지 못했어", error.localizedDescription)
        }
    }

    @objc private func showHelp() { showAlert("ScreenInk 단축키", AppController.helpText) }

    private func showAlert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    static let helpText = """
    어디서나
      ⌃⌥D   그리기 켜기/끄기 (메뉴 막대 아이콘 왼쪽 클릭과 같음)
      ⌃⌥G   고스트 모드: 그림은 남기고 클릭은 아래 앱으로. fn을 누른 채 그리기

    그리기 중
      P 펜 · L 선 · A 화살표 · R 사각형 · O 원 · T 텍스트 · E 지우개 · H 이동
      1–8 색 · [ ] 굵기 · 스크롤로 굵기(지우개·손전등이면 크기)
      ⌥ 누른 채 펜을 떼기   끝에 화살촉
      ⌃⌥ 누른 채 드래그     지우개
      Shift 드래그           45° 선 / 정사각형·정원
      Shift만 탭 또는 F      손전등
      ⌃1 … ⌃0               번호 배지
      ⌘Z / ⇧⌘Z            실행 취소 / 다시
      ⌘⌫                   이 화면 지우기
      ⌘W                   화이트보드
      ⌘C                   그림을 클립보드로 복사
      ⌘S                   그림을 데스크톱에 PNG로 저장
      Esc                  그리기 끝내기 (텍스트 입력 중이면 입력 취소)
    """
}
