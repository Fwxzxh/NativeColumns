import AppKit
import Columns

@MainActor
enum FocusRecovery {
    case stop, retry, activate(Window)

    static func onReturn(to space: UInt64, layout: Strip, history: SpaceFocus) -> Self {
        guard AXIsProcessTrusted(), let desktop = Desktop.current(), desktop.id == space,
              NSEvent.pressedMouseButtons == 0 else { return .stop }
        let reading = Window.focusReading()
        var focused: UInt32?
        if case let .window(id) = reading {
            if layout.order.contains(id), desktop.contains(id) { return .stop }
            focused = id
        }
        guard reading != .unavailable, let visible = Window.visibleIDs() else { return .retry }
        if let focused, visible.contains(focused) { return .retry }
        let members = Set(layout.order)
        let windows = Window.scan(desktop).filter { members.contains($0.id) }
        guard Desktop.currentID() == space else { return .stop }
        guard let target = history.recovery(in: space, live: windows.map(\.record), focused: focused, visible: visible),
              let selected = windows.first(where: { $0.id == target.id }) else { return .retry }
        guard Window.focusReading() == reading, desktop.contains(target.id), Desktop.currentID() == space else { return .stop }
        return .activate(selected)
    }

    static func afterClose(_ closed: SavedWindow, target: Window, began: TimeInterval) -> Self {
        guard Desktop.currentID() == closed.space, AXIsProcessTrusted(),
              let owner = NSWorkspace.shared.frontmostApplication,
              owner.processIdentifier == closed.pid || owner.bundleIdentifier == "com.apple.finder",
              NSEvent.pressedMouseButtons == 0,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
                > ProcessInfo.processInfo.systemUptime - began else { return .stop }
        let reading = Window.focusReading()
        if case let .window(id) = reading, id != closed.id { return .stop }
        guard let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
                as? [[String: Any]] else { return .stop }
        guard readyAfterClose(closed, target: target.id, owner: owner.processIdentifier, reading: reading,
                              rows: rows, hasNoWindows: Window.hasNoWindows(closed.pid)) else { return .retry }
        guard let desktop = Desktop.current(), desktop.id == closed.space,
              desktop.contains(target.id), !target.app.isTerminated, !target.app.isHidden,
              Window.focusReading() == reading, NSWorkspace.shared.frontmostApplication == owner else { return .stop }
        return .activate(target)
    }

    static func readyAfterClose(_ closed: SavedWindow, target: UInt32, owner: pid_t, reading: Window.FocusReading,
                                rows: [[String: Any]], hasNoWindows: @autoclosure () -> Bool) -> Bool {
        guard rows.contains(where: { $0["kCGWindowNumber"] as? UInt32 == target }) else { return false }
        func ownedWindow(_ row: [String: Any]) -> Bool {
            row["kCGWindowOwnerPID"] as? pid_t == owner && row["kCGWindowLayer"] as? Int == 0
        }
        if reading == .unavailable, rows.contains(where: ownedWindow) { return false }
        guard let fading = rows.first(where: { $0["kCGWindowNumber"] as? UInt32 == closed.id }) else { return true }
        // AppKit can keep a closed window on screen. Transparency alone is not proof of closure.
        return owner == closed.pid && reading == .missing && Window.isFading(fading)
            && !rows.contains { ownedWindow($0) && $0["kCGWindowNumber"] as? UInt32 != closed.id }
            && hasNoWindows()
    }
}
