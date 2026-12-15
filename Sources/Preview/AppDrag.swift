import AppKit
import SwiftUI

struct AppDragIcon: NSViewRepresentable {
    let verify: () -> Void

    func makeNSView(context: Context) -> AppDragView {
        AppDragView(url: Bundle.main.bundleURL)
    }

    func updateNSView(_ view: AppDragView, context: Context) {
        view.verify = verify
    }
}

final class AppDragView: NSView, NSDraggingSource {
    let url: URL
    private let icon: NSImage
    var verify: (() -> Void)?

    init(url: URL) {
        self.url = url
        icon = NSWorkspace.shared.icon(forFile: url.path)
        super.init(frame: NSRect(x: 0, y: 0, width: 48, height: 48))
        toolTip = "Arrastra NativeColumns a la lista de Accesibilidad"
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(toolTip)
    }

    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) { icon.draw(in: bounds) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {}

    func dragItem() -> NSDraggingItem? {
        guard url.isFileURL, url.pathExtension == "app" else { return nil }
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(bounds, contents: icon)
        return item
    }

    override func mouseDragged(with event: NSEvent) {
        guard let item = dragItem() else { return }
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint,
                         operation: NSDragOperation) {
        verify?()
    }
}
