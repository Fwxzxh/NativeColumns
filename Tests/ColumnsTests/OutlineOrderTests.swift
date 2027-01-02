import AppKit
import Columns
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

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_WINDOW_ORDER"] == "1"))
func freeWindowDragTracksWindowServerWithoutChangingFocus() throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let target = NSPanel(contentRect: CGRect(x: 100, y: 100, width: 340, height: 240),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let border = OutlinePanel()
    defer { border.orderOut(nil); target.orderOut(nil) }
    target.hidesOnDeactivate = false
    target.ignoresMouseEvents = true
    target.orderFrontRegardless()
    let prefs = Preferences()
    let id = UInt32(target.windowNumber)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
    let initial = try #require(Window.serverBounds(id))
    border.draw(initial, id: id, owner: getpid(), windowAbove: nil, preferences: prefs)
    let gap = CGFloat(prefs.borderGap)
    let margin = CGFloat(prefs.thickness) + gap
    for step in 0..<60 {
        // Repeated reversals on both axes, including one simultaneous resize.
        let phase = step % 20
        let delta = CGFloat(min(phase, 20 - phase))
        let frame = CGRect(x: 100 + delta * 28, y: 100 + delta * 6, width: step < 30 ? 340 : 380, height: 240)
        target.setFrame(frame, display: false)
        let deadline = Date(timeIntervalSinceNow: 0.2)
        let expected = CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY,
                              width: frame.width, height: frame.height)
        while Window.serverBounds(id) != expected && Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.004))
        }
        let observed = try #require(Window.serverBounds(id))
        let translating = border.frame.size == frame.insetBy(dx: -margin, dy: -margin).size
        border.followDrag(observed, gap: gap)
        if translating && step > 0 {
            let committed = try #require(Window.serverBounds(UInt32(border.windowNumber)))
            #expect(committed == observed.insetBy(dx: -margin, dy: -margin))
        }
        #expect(border.frame == frame.insetBy(dx: -margin, dy: -margin))
        #expect(border.outlinedID == id && !border.isKeyWindow)
        #expect(border.frame.maxY == screen.frame.maxY - observed.minY + margin)
    }
    // Returning to the original size must restore the stroke, not just its panel.
    target.setFrame(CGRect(x: 100, y: 100, width: 340, height: 240), display: false)
    border.orderOut(nil)
    border.draw(initial, id: id, owner: getpid(), windowAbove: nil, preferences: prefs)
    let artwork = try #require(border.contentView?.layer?.sublayers?.first)
    #expect(artwork.bounds.size == border.frame.size)
    #expect(border.frame.size == initial.insetBy(dx: -margin, dy: -margin).size)
}

@Test func freeWindowTrackingExcludesTilingAndAuxiliaryWindows() {
    var facts = WindowFacts("test")
    facts.role = kAXWindowRole
    facts.subrole = kAXStandardWindowSubrole
    facts.movable = true
    #expect(FocusMonitor.freeWindow(facts, mode: .floating, tiledDesktop: true))
    #expect(FocusMonitor.freeWindow(facts, mode: .tiled, tiledDesktop: false))
    #expect(!FocusMonitor.freeWindow(facts, mode: .tiled, tiledDesktop: true))
    #expect(!FocusMonitor.freeWindow(facts, mode: .ignored, tiledDesktop: false))
    #expect(!FocusMonitor.freeWindow(facts, mode: .deferred, tiledDesktop: false))
    facts.modal = true
    #expect(!FocusMonitor.freeWindow(facts, mode: .floating, tiledDesktop: false))
    facts.modal = false
    facts.subrole = kAXDialogSubrole
    #expect(!FocusMonitor.freeWindow(facts, mode: .floating, tiledDesktop: true))
}
