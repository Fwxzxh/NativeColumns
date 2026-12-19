import AppKit
import Testing
@testable import Preview

// Opt in on a Mac with WindowServer. This briefly orders nonactivating test panels.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_WINDOW_ORDER"] == "1"))
func focusOutlineStaysBelowOverlays() throws {
    _ = NSApplication.shared
    let frame = NSRect(x: 100, y: 100, width: 300, height: 200)
    func panel(_ level: NSWindow.Level) -> NSPanel {
        let p = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = level
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.orderFrontRegardless()
        return p
    }
    let first = panel(.normal)
    let second = panel(.normal)
    let dialog = panel(.normal)
    let pip = panel(.floating)
    let border = OutlinePanel()
    defer { for p in [border, pip, dialog, second, first] { p.orderOut(nil) } }
    let prefs = Preferences()
    let screen = try #require(NSScreen.screens.first)
    let rect = CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    func stack() -> [Int] {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08))
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]]
        return rows?.compactMap { $0["kCGWindowNumber"] as? Int } ?? []
    }
    func check(_ target: NSPanel) throws {
        let before = stack()
        let index = try #require(before.firstIndex(of: target.windowNumber))
        let above = index > 0 ? UInt32(before[index - 1]) : nil
        border.draw(rect, id: UInt32(target.windowNumber), owner: getpid(), windowAbove: above, preferences: prefs)
        let after = stack()
        let ids = [pip, dialog, border, target].map(\.windowNumber)
        #expect(after.filter { ids.contains($0) } == ids)
        #expect(border.level == .normal)
    }
    try check(first)
    try check(second)
    try check(second)
    border.orderOut(nil)
    try check(first)
}
