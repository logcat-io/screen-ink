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

        NotificationCenter.default.addObserver(self, selector: #selector(registerHotKeys),
                                               name: Shortcuts.didChange, object: nil)
        registerHotKeys()

        let timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--demo") { overlays.forEach { $0.canvas.loadDemo() } }
        if args.contains("--start") { startDrawing() } else { updateVisibility() }
        if args.contains("--shortcuts") { openShortcuts() }
        if args.contains("--colors") { openColors() }
    }

    /// 단축키가 바뀌거나 설정 창에서 녹화를 시작·종료할 때마다 전역 단축키를 다시 건다.
    @objc private func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        guard !Shortcuts.shared.isRecording else { return }
        if let combo = Shortcuts.shared.combo(for: .toggleDrawing) {
            center.register(keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                self?.toggleDrawing()
            }
        }
        if let combo = Shortcuts.shared.combo(for: .toggleGhost) {
            center.register(keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                self?.toggleGhost()
            }
        }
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
            window.canvas.advanceFading()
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
        statusItem?.button?.image = LogoMark.statusImage(active: drawing, ghost: settings.ghost)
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
        func item(_ title: String, _ action: Selector, checked: Bool = false, shortcut: ShortcutAction? = nil) {
            var text = title
            if let shortcut, let combo = Shortcuts.shared.combo(for: shortcut) { text += "   \(combo.display)" }
            let entry = NSMenuItem(title: text, action: action, keyEquivalent: "")
            entry.target = self
            entry.state = checked ? .on : .off
            menu.addItem(entry)
        }
        item(drawing ? "그리기 끝내기" : "그리기 시작", #selector(toggleDrawing), shortcut: .toggleDrawing)
        item("고스트 모드 (그림 유지 · 클릭 통과 · fn으로 그리기)", #selector(toggleGhost),
             checked: settings.ghost, shortcut: .toggleGhost)
        menu.addItem(.separator())
        item("화이트보드", #selector(toggleWhiteboard), checked: settings.whiteboard)
        item("손전등", #selector(toggleFlashlight), checked: settings.flashlight)
        item("커서 헤일로", #selector(toggleHalo), checked: settings.halo)
        item("사라지는 잉크", #selector(toggleFading), checked: settings.fading, shortcut: .fading)
        let timingItem = NSMenuItem(title: "사라지는 시간", action: nil, keyEquivalent: "")
        let timingMenu = NSMenu()
        let delaySlider = NSMenuItem()
        delaySlider.view = SliderMenuView(title: "흐려지기 전 대기", value: settings.fadeDelay,
                                          range: Settings.fadeDelayRange, step: 0.05) { [weak self] in
            self?.settings.fadeDelay = $0
        }
        timingMenu.addItem(delaySlider)
        let durationSlider = NSMenuItem()
        durationSlider.view = SliderMenuView(title: "흐려지는 시간", value: settings.fadeDuration,
                                             range: Settings.fadeDurationRange, step: 0.05) { [weak self] in
            self?.settings.fadeDuration = $0
        }
        timingMenu.addItem(durationSlider)
        timingMenu.addItem(.separator())
        let resetTiming = NSMenuItem(
            title: "기본값으로 (대기 \(SliderMenuView.seconds(Settings.defaultFadeDelay)) · 흐려짐 \(SliderMenuView.seconds(Settings.defaultFadeDuration)))",
            action: #selector(resetFadeTiming), keyEquivalent: "")
        resetTiming.target = self
        timingMenu.addItem(resetTiming)
        timingItem.submenu = timingMenu
        menu.addItem(timingItem)
        menu.addItem(.separator())
        let paletteItem = NSMenuItem(title: "팔레트", action: nil, keyEquivalent: "")
        let paletteMenu = NSMenu()
        for (index, preset) in PalettePreset.all.enumerated() {
            let entry = NSMenuItem(title: preset.name, action: #selector(applyPreset(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = index
            entry.image = preset.swatchImage()
            entry.state = preset.matches(settings.palette) ? .on : .off
            paletteMenu.addItem(entry)
        }
        paletteMenu.addItem(.separator())
        let custom = NSMenuItem(title: "색 설정…", action: #selector(openColors), keyEquivalent: "")
        custom.target = self
        paletteMenu.addItem(custom)
        paletteItem.submenu = paletteMenu
        menu.addItem(paletteItem)
        menu.addItem(.separator())
        item("모든 화면 지우기", #selector(clearAllScreens))
        item("그림을 데스크톱에 PNG로 저장", #selector(saveAllScreens))
        menu.addItem(.separator())
        item("단축키 보기", #selector(showHelp))
        item("단축키 설정…", #selector(openShortcuts))
        item("로그인 시 자동 실행", #selector(toggleLoginItem), checked: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        item("종료", #selector(quit))
        return menu
    }

    @objc private func toggleWhiteboard() { settings.whiteboard.toggle() }
    @objc private func toggleFlashlight() { settings.flashlight.toggle() }
    @objc private func toggleHalo() { settings.halo.toggle() }
    @objc private func toggleFading() { settings.fading.toggle() }
    @objc private func resetFadeTiming() {
        settings.fadeDelay = Settings.defaultFadeDelay
        settings.fadeDuration = Settings.defaultFadeDuration
    }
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

    @objc private func showHelp() { showAlert("ScreenInk 단축키", helpText()) }

    private var shortcutsWindow: ShortcutsWindowController?
    private var colorsWindow: ColorsWindowController?

    @objc private func applyPreset(_ sender: NSMenuItem) {
        settings.apply(PalettePreset.all[sender.tag])
    }

    @objc private func openColors() {
        if colorsWindow == nil { colorsWindow = ColorsWindowController() }
        NSApp.activate(ignoringOtherApps: true)
        colorsWindow?.showWindow(nil)
        colorsWindow?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func openShortcuts() {
        if shortcutsWindow == nil { shortcutsWindow = ShortcutsWindowController() }
        NSApp.activate(ignoringOtherApps: true)
        shortcutsWindow?.showWindow(nil)
        shortcutsWindow?.window?.makeKeyAndOrderFront(nil)
    }

    private func showAlert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }

    private func helpText() -> String {
        var lines: [String] = []
        for section in ShortcutAction.sections {
            lines.append(section.title)
            for action in section.actions {
                lines.append("  \(Shortcuts.shared.display(for: action))   \(action.title)")
            }
            lines.append("")
        }
        lines.append("고정 조작")
        lines.append("  ⌥ 누른 채 펜 떼기   끝에 화살촉")
        lines.append("  ⌃⌥ 누른 채 드래그   지우개")
        lines.append("  Shift 드래그   45° 선 / 정사각형·정원")
        lines.append("  Shift만 탭   손전등")
        lines.append("  ⌃1 … ⌃0   번호 배지")
        lines.append("  스크롤   굵기 (지우개·손전등이면 크기)")
        lines.append("  고스트 모드에서 fn   누르는 동안 그리기")
        lines.append("  도구 패널 색 오른쪽 클릭   그 칸 색 바꾸기")
        lines.append("")
        lines.append("바꾸려면 메뉴 → 단축키 설정…")
        return lines.joined(separator: "\n")
    }
}
