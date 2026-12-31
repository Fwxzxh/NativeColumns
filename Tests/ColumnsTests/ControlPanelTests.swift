import AppKit
import Columns
import SwiftUI
import Testing
@testable import Preview

private func sampleItem(_ id: UInt32, _ name: String) -> MenuWindow {
    let record = SavedWindow(space: 4, id: id, pid: 1, launch: Date(), frame: .zero)
    return MenuWindow(record: record, name: name, icon: nil, title: "Ventana \(id)")
}

@Test func controlPanelDragRequiresOneLiveWindowFromSamePanel() {
    let source = PanelDrag(), other = PanelDrag()
    let windows = [sampleItem(7, "Editor")]
    let value = source.payload(7)
    #expect(source.source([value], windows: windows) == 7)
    #expect(other.source([value], windows: windows) == nil)
    #expect(source.source([value], windows: []) == nil)
    #expect(source.source([value, value], windows: windows) == nil)
    #expect(source.source([source.payload(99)], windows: windows) == nil)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func controlPanelFitsDesktopAndFloatingLayouts() throws {
    _ = NSApplication.shared
    let spaces = (1...9).map { SpaceInfo(id: UInt64($0), key: String($0), number: $0, current: $0 == 4) }
    let names = ["Arc", "Zed", "Ghostty", "Linear", "ChatGPT", "Telegram"]
    let items = names.enumerated().map { index, app in
        let item = sampleItem(UInt32(index + 1), app)
        return MenuWindow(record: item.record, name: app, icon: NSWorkspace.shared.icon(forFile: "/Applications/\(app).app"),
                          title: index == 1 ? "NativeColumns" : item.title)
    }
    var strip = Strip()
    strip.update(windows: [1,2,3,4], focused: 2)
    _ = strip.navigate(.groupLeft, from: 4)
    let keyboard = KeyboardModel()
    for tiled in [true, false] {
        let view = ControlView(keyboard: keyboard, spaces: spaces, occupied: [1,2,4,7],
                               trusted: true, available: true, diagram: tiled ? strip.diagram() : nil,
                               columns: tiled ? strip.columnInfo : [], windows: items, focus: 2,
                               motionWarnings: [], message: nil, accent: .blue) { _ in }
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        #expect(size.width == 402)
        #expect(size.height > 200 && size.height < 615)
        if let path = ProcessInfo.processInfo.environment["NC_PANEL_RENDER"] {
            let window = ControlPanel()
            window.appearance = NSAppearance(named: .darkAqua)
            window.setContentSize(size)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-\(tiled).png"))
        }
    }
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["NC_TEST_MENU"] == "1"))
func controlPanelSurvivesSpaceChangesAndCancelsPendingRefreshOnDismiss() async throws {
    _ = NSApplication.shared
    let item = NSStatusBar.system.statusItem(withLength: 60)
    let panel = ControlPanel()
    defer { panel.dismiss(); NSStatusBar.system.removeStatusItem(item) }
    let button = try #require(item.button)
    let keyboard = KeyboardModel()
    func present(_ number: Int) {
        let space = SpaceInfo(id: UInt64(number), key: String(number), number: number, current: true)
        let view = ControlView(keyboard: keyboard, spaces: [space], occupied: [], trusted: true,
                               available: true, diagram: nil, columns: [], windows: [], focus: nil,
                               motionWarnings: [], message: nil, accent: .blue) { _ in }
        panel.present(view, from: button)
    }
    present(4)
    let original = panel.windowNumber
    let originalView = try #require(panel.contentView)
    #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
    #expect(!panel.canBecomeKey)
    var updates: [Int] = []
    panel.refreshAfterSwitch { updates.append(2) }
    panel.refreshAfterSwitch { updates.append(1); present(1) }
    try await Task.sleep(for: .milliseconds(180))
    #expect(panel.isVisible && panel.windowNumber == original)
    // Short screens wrap the panel in a scroll view.
    let refreshed = try #require(panel.contentView)
    #expect(refreshed !== originalView)
    #expect(updates == [1])
    panel.dismiss()
    try await Task.sleep(for: .milliseconds(400))
    #expect(updates == [1])
    #expect(!panel.isVisible)
}
