import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class AppController: NSObject, NSApplicationDelegate, CanvasHost {
    static let stateDidChange = Notification.Name("ScreenInkStateDidChange")
    private var statusItem: NSStatusItem!
    private var overlays: [OverlayWindow] = []
    private var detachedItems: [CGDirectDisplayID: [Item]] = [:]
    private var panel: ToolPanel!
    private var timer: Timer?
    private var previousApp: NSRunningApplication?
    private(set) var drawing = false
    /// 그림 고정 중 ⌃를 누르고 있는 동안만 true. 그동안 클릭 통과를 끄고 그림을 받는다.
    /// ⌃는 어떤 키보드든 macOS에 보낸다(외장 키보드는 fn을 안 보내는 경우가 많다).
    private var fnDrawing = false
    /// 그리기 모드에서 ⌃를 누르고 있는 동안 true. 그동안 클릭은 아래 앱으로 간다(그림 고정 중 ⌃가 그리기인 것과 반대).
    private var controlPassing = false
    /// 그리는 중에 고정을 켜서 그리기가 끝났으면 true. 고정을 풀면 그리기 모드로 돌아간다.
    private var resumeDrawingOnUnpin = false
    /// 지금 눌린 수정 키와 마우스 버튼. 테스트에서 ⌃를 흉내 내려고 바꿔 끼울 수 있게 해 둔다.
    var currentModifiers: () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags }
    var currentMouseButtons: () -> Int = { NSEvent.pressedMouseButtons }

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
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: Settings.didChange, object: nil)
        registerHotKeys()

        let timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let args = ProcessInfo.processInfo.arguments
        if !UserDefaults.standard.bool(forKey: "onboardingShown"),
           !args.contains(where: { ["--demo", "--start", "--shortcuts", "--colors", "--settings"].contains($0) }) {
            DispatchQueue.main.async { [weak self] in self?.showOnboarding() }
        }
        if args.contains("--demo") { overlays.forEach { $0.canvas.loadDemo() } }
        if args.contains("--start") { startDrawing() } else { updateVisibility() }
        if args.contains("--shortcuts") { openShortcuts() }
        if args.contains("--colors") { openColors() }
        if args.contains("--settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, let anchor = self.statusItem.button?.window?.frame else { return }
                self.toggleSettings(anchor: anchor, below: true)
            }
        }
    }

    /// 단축키가 바뀌거나 설정 창에서 녹화를 시작·종료할 때마다 전역 단축키를 다시 건다.
    @objc private func registerHotKeys() {
        let center = HotKeyCenter.shared
        center.unregisterAll()
        var errors: [String] = []
        defer {
            center.registrationErrors = errors
            statusItem.button?.toolTip = errors.isEmpty
                ? L("ScreenInk · 왼쪽 클릭: 그리기 · 오른쪽 클릭: 설정", "ScreenInk · Click: draw · Right-click: settings")
                : L("전역 단축키 등록 실패 · 설정 → 단축키에서 다른 조합을 골라 줘\n",
                    "Some global shortcuts couldn't be registered. Pick another combination in Settings → Shortcuts.\n")
                    + errors.joined(separator: "\n")
        }
        guard !Shortcuts.shared.isRecording else { return }
        let actions: [(ShortcutAction, () -> Void)] = [
            (.toggleDrawing, { [weak self] in self?.toggleDrawing() }),
            (.toggleGhost, { [weak self] in self?.toggleGhost() }),
            (.haloAnywhere, { [weak self] in self?.toggleHalo() }),
        ]
        for (action, handler) in actions {
            guard let combo = Shortcuts.shared.combo(for: action) else { continue }
            let status = center.register(keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers, handler: handler)
            if status != noErr { errors.append("\(action.title) (\(combo.display)): " + L("등록 실패", "failed") + " [\(status)]") }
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
                if let items = detachedItems.removeValue(forKey: screen.displayID) {
                    window.canvas.replaceItems(items)
                }
                next.append(window)
            }
        }
        for window in overlays where !next.contains(window) {
            window.canvas.commitText()
            detachedItems[window.displayID] = window.canvas.items
            window.orderOut(nil)
        }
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
        controlPassing = false
        resumeDrawingOnUnpin = false
        updateVisibility()
        NSApp.activate(ignoringOtherApps: true)
        if let window = overlayUnderMouse() ?? overlays.first {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(window.canvas)
        }
    }

    /// Esc와 도구 패널의 종료 버튼. 그림 고정 중 ⌃로 그리다가 누르면 고정을 풀고 그림을 숨긴다.
    func exitDrawing() {
        if drawing { exitDrawing(restoreFocus: true); return }
        guard settings.ghost else { return }
        resumeDrawingOnUnpin = false
        settings.ghost = false
        updateVisibility()
    }

    private func exitDrawing(restoreFocus: Bool) {
        guard drawing else { return }
        overlays.forEach { $0.canvas.commitText() }
        drawing = false
        // 스포트라이트는 그리기 모드의 도구다. 커서 링과 달리 그리기를 끝내면 같이 끈다.
        settings.flashlight = false
        updateVisibility()
        // 그림 고정이면 그리기를 끝내도 그림이 남는다. 모르고 켜 둔 사람은 "안 지워진다"고 느끼니 이유와 끄는 법을 알려 준다.
        if settings.ghost, overlays.contains(where: { !$0.canvas.items.isEmpty }) {
            let off = Shortcuts.shared.combo(for: .toggleGhost).map { L(" · \($0.display)로 풀면 사라져", " · \($0.display) to unpin") } ?? ""
            overlayUnderMouse()?.canvas.showHint(L("그림 고정 중이라 그림을 남겨 뒀어", "Drawings stay pinned") + off, duration: 3)
        }
        if restoreFocus, let app = previousApp, !app.isTerminated { app.activate(options: []) }
        previousApp = nil
    }

    @objc func toggleGhost() {
        settings.ghost.toggle()
        // 고정은 "그림은 띄워 두고 화면을 쓴다"는 뜻이다. 그리는 중에 켜면 그리기를 끝내서 클릭이 바로 아래 앱으로 가게 하고,
        // 고정을 풀면 그리던 상태로 돌려놓는다.
        if settings.ghost, drawing {
            exitDrawing()
            resumeDrawingOnUnpin = true
        } else if !settings.ghost, resumeDrawingOnUnpin {
            resumeDrawingOnUnpin = false
            startDrawing()
        }
        updateVisibility()
        // 그림 고정 중에는 클릭이 아래 앱으로 가서, 켜자마자 "왜 안 그려지지" 하기 쉽다. 쓰는 법을 잠깐 띄운다.
        let canvas = overlayUnderMouse()?.canvas
        if settings.ghost {
            canvas?.showHint(L("그림 고정 켬 · 클릭은 아래 앱으로 · ⌃ 누른 채 그리기", "Pinned · clicks go to the app below · hold ⌃ to draw"),
                             duration: 3)
        } else if drawing {
            canvas?.showHint(L("그림 고정 끔", "Unpinned"), duration: 1.5)
        }
    }

    /// 커서 링을 어디서 켜고 끄든(단축키·설정 패널·도구 단축키) 오버레이를 띄울지 다시 정한다.
    private var shownHalo = false
    @objc private func settingsChanged() {
        if settings.halo != shownHalo { updateVisibility() }
    }

    func toggleHalo() {
        settings.halo.toggle()
        if drawing || settings.ghost {
            overlayUnderMouse()?.canvas.showHint(settings.halo ? L("커서 링 켬", "Cursor ring on") : L("커서 링 끔", "Cursor ring off"))
        }
    }

    private func updateVisibility() {
        // 커서 링은 그리기가 꺼져 있어도 보여야 해서, 링만 켜져 있으면 그림은 숨기고 클릭은 통과시킨 채 오버레이를 띄운다.
        shownHalo = settings.halo
        let showsDrawings = drawing || settings.ghost
        let show = showsDrawings || settings.halo
        let interactive = drawing || fnDrawing
        for window in overlays {
            window.ignoresMouseEvents = !interactive || scrollPassing || controlPassing
            window.canvas.drawingActive = interactive
            window.canvas.showsDrawings = showsDrawings
            if show {
                if !window.isVisible { window.orderFrontRegardless() }
            } else {
                window.orderOut(nil)
            }
        }
        updateEditorWindowLevels()
        if drawing { panel.show(near: screenUnderMouse()) } else { panel.orderOut(nil) }
        updateStatusIcon()
        NotificationCenter.default.post(name: AppController.stateDidChange, object: nil)
    }

    // MARK: - 스크롤 통과

    /// 그리는 중 스크롤하면 잠깐 클릭 통과로 바꿔 아래 앱이 스크롤을 받게 한다.
    /// 첫 스크롤 한 번은 캔버스가 받아서 이 함수를 부르고, 그 뒤의 스크롤은 아래 앱으로 간다.
    /// 아래 앱으로 간 스크롤은 전역 모니터로 보며 기한을 늘리고, 멈춘 뒤 잠깐 지나면 다시 그리기를 받는다.
    private var scrollPassing = false
    private var scrollPassUntil: TimeInterval = 0
    private var scrollMonitor: Any?
    static let scrollPassLinger: TimeInterval = 0.35

    func passScroll(from canvas: CanvasView) {
        scrollPassUntil = ProcessInfo.processInfo.systemUptime + AppController.scrollPassLinger
        if scrollMonitor == nil {
            scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.scrollPassing else { return }
                    self.scrollPassUntil = ProcessInfo.processInfo.systemUptime + AppController.scrollPassLinger
                }
            }
        }
        guard !scrollPassing else { return }
        scrollPassing = true
        updateVisibility()
    }

    private func endScrollPassIfIdle() {
        guard scrollPassing, ProcessInfo.processInfo.systemUptime >= scrollPassUntil, currentMouseButtons() == 0 else { return }
        scrollPassing = false
        updateVisibility()
    }

    @objc private func tick() {
        endScrollPassIfIdle()
        let location = NSEvent.mouseLocation
        for window in overlays where window.isVisible {
            window.canvas.mouse = NSMouseInRect(location, window.frame, false) ? window.convertPoint(fromScreen: location) : nil
            window.canvas.advanceFading()
        }
        // 그리기 모드에서 ⌃를 누른 동안은 클릭 통과. 버튼을 누른 채로는 바꾸지 않아서 긋던 획이나 아래 앱의 드래그가 끊기지 않는다.
        let control = drawing && currentModifiers().contains(.control)
        if control != controlPassing, currentMouseButtons() == 0 {
            controlPassing = control
            updateVisibility()
        }
        guard !drawing, settings.ghost else {
            if fnDrawing {
                fnDrawing = false
                updateVisibility()
            }
            return
        }
        let mods = currentModifiers()
        let fn = mods.contains(.control)
        // 그리는 도중 ⌃를 먼저 떼도 획이 끊기지 않게, 버튼을 놓은 뒤에만 클릭 통과로 돌아간다.
        if fn != fnDrawing, fn || currentMouseButtons() == 0 {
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
    func redoActive() { activeCanvas?.redo() }
    func adjustActiveSize(_ direction: CGFloat) { activeCanvas?.adjustSize(direction) }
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
        appMenu.addItem(withTitle: L("ScreenInk 종료", "Quit ScreenInk"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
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
        statusItem.button?.sendAction(on: [.leftMouseUp])
        // 오른쪽·⌃·⌥ 클릭은 버튼에 닿기 전에 여기서 가로챈다. 버튼 action에 맡기면 macOS가
        // 오른쪽 클릭을 왼쪽 클릭처럼 넘겨서 그리기 모드가 켜져 버리는 일이 있었다.
        statusMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .rightMouseUp]) { [weak self] event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                // 모니터마다 메뉴 막대 아이콘 창이 따로 있다. 우리 앱의 메뉴 막대 창은 이 아이콘뿐이라 어느 쪽이든 받는다.
                guard let self, let window = event.window, window.className.contains("StatusBar") else { return false }
                return self.handleStatusMouse(type: event.type, flags: event.modifierFlags, anchor: window.frame)
            }
            return handled ? nil : event
        }
        updateStatusIcon()
    }

    private var statusMonitor: Any?

    /// 메뉴 막대 아이콘에 들어온 마우스 이벤트 중 설정 패널 쪽이면 처리하고 true.
    private func handleStatusMouse(type: NSEvent.EventType, flags: NSEvent.ModifierFlags, anchor: CGRect) -> Bool {
        switch type {
        case .rightMouseDown:
            toggleSettings(anchor: anchor, below: true)
            return true
        case .rightMouseUp:
            return true
        case .leftMouseDown where flags.contains(.control) || flags.contains(.option):
            toggleSettings(anchor: anchor, below: true)
            return true
        default:
            return false
        }
    }

    private func openSettingsFromStatusItem(anchor: CGRect? = nil) {
        guard let anchor = anchor ?? statusItem.button?.window?.frame else { return }
        toggleSettings(anchor: anchor, below: true)
    }

    private func updateStatusIcon() {
        statusItem?.button?.image = LogoMark.statusImage(active: drawing, ghost: settings.ghost)
    }

    /// 왼쪽 클릭은 그리기 토글. 오른쪽·⌃·⌥ 클릭은 위 모니터가 먼저 처리하지만,
    /// 혹시 버튼 action으로 넘어와도 그리기를 켜지 않고 설정 패널을 연다.
    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        let rightButton = [.rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp].contains(event?.type)
        let modified = event?.modifierFlags.contains(.control) == true || event?.modifierFlags.contains(.option) == true
        if rightButton || modified {
            if settingsPanel?.isVisible != true {
                openSettingsFromStatusItem(anchor: NSApp.currentEvent?.window?.frame)
            }
            return
        }
        settingsPanel?.hide()
        toggleDrawing()
    }

    private var settingsPanel: SettingsPanel?

    func toggleSettings(anchor: CGRect, below: Bool) {
        if let panel = settingsPanel, panel.isVisible {
            // 한 번의 오른쪽 클릭이 action을 두 번 보내도 열자마자 닫히지 않게 한다.
            if !panel.justOpened { panel.hide() }
            return
        }
        if settingsPanel == nil {
            let panel = SettingsPanel(controller: self)
            panel.onHide = { [weak self] in self?.returnKeyToCanvas() }
            settingsPanel = panel
        }
        settingsPanel?.show(anchor: anchor, below: below)
    }

    /// 도구 패널 톱니·오른쪽 클릭. 그리는 중엔 메뉴 막대가 오버레이에 덮여 있어서 여기가 설정 입구다.
    func toggleSettingsFromPanel() {
        toggleSettings(anchor: panel.frame, below: false)
    }

    private func returnKeyToCanvas() {
        guard drawing, let window = overlayUnderMouse() ?? overlays.first else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(window.canvas)
    }

    @objc func resetFadeTiming() {
        settings.fadeDelay = Settings.defaultFadeDelay
        settings.fadeDuration = Settings.defaultFadeDuration
    }
    @objc func clearAllScreens() {
        detachedItems.removeAll()
        overlays.forEach { $0.canvas.clearAll() }
    }
    @objc func quit() { NSApp.terminate(nil) }

    private var saveFeedback: SaveFeedback?

    @objc func saveAllScreens() {
        overlays.forEach { $0.canvas.commitText() }
        let candidates = overlays.filter { !$0.canvas.items.isEmpty }
        guard !candidates.isEmpty else {
            showAlert(L("저장할 그림이 없어", "Nothing to save"),
                      L("그림이나 글자를 넣은 뒤 다시 저장해 줘.", "Draw or type something first, then save again."))
            return
        }
        var saved: [URL] = []
        var failures: [String] = []
        for window in candidates {
            if let url = window.canvas.saveSnapshot() {
                saved.append(url)
            } else {
                let reason = window.canvas.lastSnapshotError?.localizedDescription ?? L("알 수 없는 오류", "Unknown error")
                failures.append(L("화면", "Display") + " \(window.displayID): \(reason)")
            }
        }
        if !failures.isEmpty {
            let success = saved.isEmpty ? "" : L("\(saved.count)개 화면은 사진/ScreenInk에 저장했어.\n\n",
                                                 "Saved \(saved.count) screen(s) to Pictures/ScreenInk.\n\n")
            showAlert(saved.isEmpty ? L("그림을 저장하지 못했어", "Couldn't save the drawing")
                                    : L("일부 그림을 저장하지 못했어", "Some drawings weren't saved"),
                      success + failures.joined(separator: "\n"))
        }
        presentSaved(saved)
    }

    /// 그리는 중 ⌘S. 그 화면만 저장한다.
    func saveScreen(_ canvas: CanvasView) {
        canvas.commitText()
        guard !canvas.items.isEmpty else {
            canvas.showHint(L("저장할 그림이 없어", "Nothing to save"))
            NSSound.beep()
            return
        }
        if let url = canvas.saveSnapshot() {
            presentSaved([url])
        } else {
            showAlert(L("그림을 저장하지 못했어", "Couldn't save the drawing"),
                      canvas.lastSnapshotError?.localizedDescription ?? L("알 수 없는 오류", "Unknown error"))
        }
    }

    /// 저장한 파일을 알린다. 그리는 중이면 비모달 안내로, 아니면 Finder에서 바로 보여 준다.
    private func presentSaved(_ saved: [URL]) {
        guard !saved.isEmpty else { return }
        if drawing || settings.ghost {
            settingsPanel?.hide()
            overlayUnderMouse()?.canvas.showHint(L("사진/ScreenInk에 저장했어 · \(saved.count)개 파일",
                                                   "Saved to Pictures/ScreenInk · \(saved.count) file(s)"), duration: 2.5)
            saveFeedback?.close()
            saveFeedback = SaveFeedback(count: saved.count, screen: screenUnderMouse()) { [weak self] in
                if self?.drawing == true { self?.exitDrawing(restoreFocus: false) }
                NSWorkspace.shared.activateFileViewerSelecting(saved)
            }
            saveFeedback?.show()
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(saved)
        }
    }

    @objc func toggleLoginItem() {
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    showAlert(L("로그인 시 실행 승인 필요", "Approve Open at Login"),
                              L("시스템 설정 → 일반 → 로그인 항목에서 ScreenInk를 허용해 줘.",
                                "Allow ScreenInk in System Settings → General → Login Items."))
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        } catch {
            showAlert(L("로그인 항목을 바꾸지 못했어", "Couldn't change Open at Login"), error.localizedDescription)
        }
    }

    private var shortcutsWindow: ShortcutsWindowController?
    private var colorsWindow: ColorsWindowController?
    private var onboardingWindow: OnboardingWindowController?

    @objc func showOnboarding() {
        if onboardingWindow == nil { onboardingWindow = OnboardingWindowController() }
        present(onboardingWindow)
    }

    @objc func openColors() {
        if colorsWindow == nil { colorsWindow = ColorsWindowController() }
        present(colorsWindow)
    }

    @objc func openShortcuts() {
        if shortcutsWindow == nil { shortcutsWindow = ShortcutsWindowController() }
        present(shortcutsWindow)
    }

    /// 그리는 중에 열면 오버레이에 가리지 않게 그 위 층으로 올린다.
    private func present(_ controller: NSWindowController?) {
        settingsPanel?.hide()
        guard let window = controller?.window else { return }
        updateEditorWindowLevels()
        NSApp.activate(ignoringOtherApps: true)
        controller?.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    private func updateEditorWindowLevels() {
        let overlayVisible = drawing || settings.ghost
        ColorEditor.shared.updateWindowLevel(overlaysVisible: overlayVisible)
        if !overlayVisible { saveFeedback?.close() }
        for window in [shortcutsWindow?.window, colorsWindow?.window, onboardingWindow?.window].compactMap({ $0 }) {
            window.level = overlayVisible ? NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 2) : .normal
            window.collectionBehavior = overlayVisible ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if drawing || settings.ghost || settingsPanel?.isVisible == true {
            alert.window.level = NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 4)
        }
        alert.runModal()
    }
}
