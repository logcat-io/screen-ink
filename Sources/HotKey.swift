import AppKit
import Carbon.HIToolbox

/// Carbon 전역 단축키. 손쉬운 사용 권한 없이 어느 앱에 있든 키 조합을 받는다.
@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false
    private var nextID: UInt32 = 0
    static let registrationDidChange = Notification.Name("ScreenInkHotKeyRegistrationDidChange")
    var registrationErrors: [String] = [] {
        didSet { NotificationCenter.default.post(name: Self.registrationDidChange, object: nil) }
    }

    @discardableResult
    func register(keyCode: Int, modifiers: Int, handler: @escaping () -> Void) -> OSStatus {
        if !installed {
            let status = install()
            guard status == noErr else { return status }
        }
        // 이미 큐에 들어간 이전 등록의 이벤트가 새 동작을 실행하지 않도록 ID를 재사용하지 않는다.
        nextID += 1
        let id = nextID
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x53_49_4E_4B), id: id) // 'SINK'
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref {
            refs.append(ref)
            handlers[id] = handler
        } else {
            NSLog("ScreenInk: hot key %d registration failed (%d)", keyCode, status)
        }
        return status
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        handlers.removeAll()
    }

    func fire(_ id: UInt32) { handlers[id]?() }

    private func install() -> OSStatus {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), hotKeyEventHandler, 1, &spec, nil, nil)
        installed = status == noErr
        return status
    }
}

private func hotKeyEventHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
    )
    guard status == noErr else { return status }
    guard hotKeyID.signature == OSType(0x53_49_4E_4B) else { return OSStatus(eventNotHandledErr) }
    let id = hotKeyID.id
    Task { @MainActor in HotKeyCenter.shared.fire(id) }
    return noErr
}
