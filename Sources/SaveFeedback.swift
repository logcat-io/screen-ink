import AppKit
import SwiftUI

/// 그리기 입력과 키 창을 유지한 채 저장 위치를 알려 주는 작은 안내.
final class SaveFeedback: NSWindowController {
    private var dismissWork: DispatchWorkItem?

    init(count: Int, screen: NSScreen?, reveal: @escaping () -> Void) {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        super.init(window: panel)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: OverlayWindow.overlayLevel.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let hosting = NSHostingView(rootView: SaveFeedbackView(count: count, reveal: { [weak self] in
            self?.close()
            reveal()
        }, dismiss: { [weak self] in self?.close() }))
        panel.contentView = hosting
        panel.setContentSize(hosting.fittingSize)
        let area = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        panel.setFrameOrigin(CGPoint(x: max(area.minX, area.maxX - panel.frame.width - 24), y: area.minY + 24))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show() {
        window?.orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in self?.close() }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    override func close() {
        dismissWork?.cancel()
        dismissWork = nil
        super.close()
    }
}

private struct SaveFeedbackView: View {
    let count: Int
    let reveal: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("사진/ScreenInk에 저장했어", "Saved to Pictures/ScreenInk")).font(.system(size: 13, weight: .semibold))
                Text(L("PNG 파일 \(count)개", count == 1 ? "1 PNG file" : "\(count) PNG files")).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Button(L("Finder에서 보기", "Show in Finder"), action: reveal).controlSize(.small)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L("저장 안내 닫기", "Dismiss"))
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .fixedSize()
    }
}
