import AppKit

/// 누르면 다음 키 조합을 녹화하는 버튼. Esc는 취소, ⌫는 단축키 끄기.
final class ShortcutRecorder: NSButton {
    let shortcutAction: ShortcutAction
    var onRecord: ((_ displaced: [ShortcutAction]) -> Void)?
    var onReject: ((String) -> Void)?

    private var recording = false {
        didSet {
            guard recording != oldValue else { return }
            Shortcuts.shared.isRecording = recording
            refresh()
        }
    }

    init(action: ShortcutAction) {
        shortcutAction = action
        super.init(frame: .zero)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        self.action = #selector(startRecording)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 140).isActive = true
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func refresh() {
        title = recording ? L("키를 누르세요…", "Press keys…") : Shortcuts.shared.display(for: shortcutAction)
        font = Shortcuts.shared.isCustomized(shortcutAction) && !recording
            ? .boldSystemFont(ofSize: NSFont.systemFontSize)
            : .systemFont(ofSize: NSFont.systemFontSize)
    }

    @objc private func startRecording() {
        window?.makeFirstResponder(self)
        recording = true
    }

    func stopRecording() { recording = false }

    override var acceptsFirstResponder: Bool { true }

    override func resignFirstResponder() -> Bool {
        recording = false
        return super.resignFirstResponder()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { return super.keyDown(with: event) }
        record(event)
    }

    private func record(_ event: NSEvent) {
        let combo = KeyCombo(event: event)
        if combo.flags.isEmpty, event.keyCode == 53 { // Esc
            recording = false
            return
        }
        if combo.flags.isEmpty, event.keyCode == 51 || event.keyCode == 117 { // ⌫ ⌦
            let displaced = Shortcuts.shared.set(nil, for: shortcutAction)
            recording = false
            onRecord?(displaced)
            return
        }
        if shortcutAction.isGlobal, !combo.isSafeForGlobal {
            NSSound.beep()
            onReject?(L("어디서나 쓰는 단축키에는 ⌘·⌃·⌥ 중 하나를 같이 눌러야 해.", "Global shortcuts need ⌘, ⌃ or ⌥."))
            return
        }
        let displaced = Shortcuts.shared.set(combo, for: shortcutAction)
        recording = false
        onRecord?(displaced)
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ShortcutsWindowController: NSWindowController, NSWindowDelegate {
    private var recorders: [ShortcutRecorder] = []
    private let registrationMessage = NSTextField(wrappingLabelWithString: "")
    private let message = NSTextField(wrappingLabelWithString: "")

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 640),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("ScreenInk 단축키", "ScreenInk Shortcuts")
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 320)
        self.init(window: window)
        window.delegate = self
        build()
        refreshRegistrationErrors()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshRegistrationErrors),
                                               name: HotKeyCenter.registrationDidChange, object: nil)
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshAll), name: Shortcuts.didChange, object: nil)
    }

    private func build() {
        guard let window else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let intro = NSTextField(wrappingLabelWithString:
            L("버튼을 누르고 새 키 조합을 입력해. Esc는 취소, ⌫는 단축키 끄기. 이미 쓰는 조합을 넣으면 원래 쓰던 쪽은 비워져.",
              "Click a button, then press the new keys. Esc cancels, ⌫ turns the shortcut off. A combination already in use moves here and the old one is cleared."))
        intro.textColor = .secondaryLabelColor
        intro.preferredMaxLayoutWidth = 370
        stack.addArrangedSubview(intro)
        registrationMessage.textColor = .systemRed
        registrationMessage.preferredMaxLayoutWidth = 370
        stack.addArrangedSubview(registrationMessage)

        for section in ShortcutAction.sections {
            let header = NSTextField(labelWithString: section.title)
            header.font = .boldSystemFont(ofSize: 13)
            stack.addArrangedSubview(header)
            stack.setCustomSpacing(4, after: header)
            if let previous = stack.arrangedSubviews.dropLast().last {
                stack.setCustomSpacing(16, after: previous)
            }
            for action in section.actions {
                stack.addArrangedSubview(row(for: action))
            }
        }

        let fixed = NSTextField(wrappingLabelWithString:
            L("바꿀 수 없는 조작: ⌥ 누른 채 펜 떼기(화살촉) · 오른쪽 버튼 드래그(지우기) · Shift 드래그(각도·비율 고정) · ⌥ 드래그(가운데서 키우기) · ⌥+스크롤(굵기) · ⌃ 누른 채 클릭(아래 앱 누르기) · 그림 고정 중 ⌃(그리기)",
              "Fixed gestures: release with ⌥ (arrowhead) · right-drag (erase) · Shift-drag (snap angle/ratio) · ⌥-drag (from center) · ⌥+scroll (size) · ⌃-click (click the app below) · ⌃ while pinned (draw)"))
        fixed.textColor = .secondaryLabelColor
        fixed.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        fixed.preferredMaxLayoutWidth = 370
        stack.addArrangedSubview(fixed)
        stack.setCustomSpacing(16, after: stack.arrangedSubviews[stack.arrangedSubviews.count - 2])

        message.textColor = .systemOrange
        message.preferredMaxLayoutWidth = 370
        stack.addArrangedSubview(message)

        let resetAll = NSButton(title: L("모두 기본값으로", "Restore All Defaults"), target: self, action: #selector(resetAllShortcuts))
        resetAll.bezelStyle = .rounded
        stack.addArrangedSubview(resetAll)

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)

        let scroll = NSScrollView(frame: window.contentLayoutRect)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = document

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        window.contentView = scroll
    }

    private func row(for action: ShortcutAction) -> NSView {
        let label = NSTextField(labelWithString: action.title)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 190).isActive = true

        let recorder = ShortcutRecorder(action: action)
        recorder.onRecord = { [weak self] displaced in self?.recorded(action, displaced: displaced) }
        recorder.onReject = { [weak self] text in self?.message.stringValue = text }
        recorders.append(recorder)

        let reset = NSButton(image: NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: L("기본값으로", "Restore default"))!,
                             target: self, action: #selector(resetOne(_:)))
        reset.isBordered = false
        reset.toolTip = L("기본값(\(action.defaultCombo?.display ?? "없음"))으로 되돌리기",
                          "Restore default (\(action.defaultCombo?.display ?? "none"))")
        reset.tag = ShortcutAction.allCases.firstIndex(of: action) ?? 0

        let row = NSStackView(views: [label, recorder, reset])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    private func recorded(_ action: ShortcutAction, displaced: [ShortcutAction]) {
        if displaced.isEmpty {
            message.stringValue = ""
        } else {
            let names = displaced.map { "‘\($0.title)’" }.joined(separator: ", ")
            message.stringValue = L("\(names)에서 쓰던 조합이라 그쪽 단축키는 비웠어.", "Cleared the shortcut for \(names), which used this combination.")
        }
    }

    @objc private func resetOne(_ sender: NSButton) {
        let action = ShortcutAction.allCases[sender.tag]
        recorded(action, displaced: Shortcuts.shared.set(action.defaultCombo, for: action))
    }

    @objc private func resetAllShortcuts() {
        Shortcuts.shared.resetAll()
        message.stringValue = ""
    }

    @objc private func refreshRegistrationErrors() {
        let errors = HotKeyCenter.shared.registrationErrors
        registrationMessage.stringValue = errors.isEmpty ? "" :
            errors.joined(separator: "\n") + L("\n다른 앱이나 시스템이 사용 중일 수 있어. 다른 키 조합을 골라 줘.",
                                                 "\nAnother app or macOS may be using it. Pick a different combination.")
        registrationMessage.isHidden = errors.isEmpty
    }

    @objc private func refreshAll() {
        recorders.forEach { $0.refresh() }
    }

    func windowDidResignKey(_ notification: Notification) {
        recorders.forEach { $0.stopRecording() }
    }

    func windowWillClose(_ notification: Notification) {
        recorders.forEach { $0.stopRecording() }
        message.stringValue = ""
    }
}
