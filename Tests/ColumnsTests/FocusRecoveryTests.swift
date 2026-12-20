import Columns
import Foundation
import Testing
@testable import Preview

@MainActor private struct CloseScene {
    let closed = SavedWindow(space: 1, id: 7, pid: 10, launch: Date(timeIntervalSince1970: 1), frame: .zero)
    let target: [String: Any] = ["kCGWindowNumber": UInt32(8), "kCGWindowOwnerPID": pid_t(20), "kCGWindowLayer": 0]
    let fading: [String: Any] = ["kCGWindowNumber": UInt32(7), "kCGWindowOwnerPID": pid_t(10),
                                 "kCGWindowLayer": 0, "kCGWindowAlpha": 0.2]

    func ready(_ rows: [[String: Any]], owner: pid_t = 10, reading: Window.FocusReading = .missing,
               empty: Bool = true) -> Bool {
        FocusRecovery.readyAfterClose(closed, target: 8, owner: owner, reading: reading,
                                      rows: rows, hasNoWindows: empty)
    }
}

@MainActor @Test func closeRecoveryRequiresVisibleTarget() {
    let scene = CloseScene()
    #expect(!scene.ready([]))
    #expect(!scene.ready([scene.fading]))
    #expect(scene.ready([scene.target]))
    #expect(scene.ready([scene.target], owner: 30, reading: .unavailable))
    #expect(!scene.ready([scene.target], owner: 20, reading: .unavailable))
}

@MainActor @Test func fadingWindowRequiresIndependentClosureEvidence() {
    let scene = CloseScene()
    let rows = [scene.fading, scene.target]
    #expect(scene.ready(rows))
    #expect(!scene.ready(rows, empty: false))
    #expect(!scene.ready(rows, reading: .window(7)))
    #expect(!scene.ready(rows, reading: .unavailable))
    #expect(!scene.ready(rows, owner: 30))
    var opaque = scene.fading
    opaque["kCGWindowAlpha"] = 1.0
    #expect(!scene.ready([opaque, scene.target]))
}

@MainActor @Test func closeRecoveryDistinguishesAnotherWindowFromAnOverlay() {
    let scene = CloseScene()
    var other = scene.fading
    other["kCGWindowNumber"] = UInt32(9)
    #expect(!scene.ready([scene.target, scene.fading, other]))
    other["kCGWindowLayer"] = 3
    #expect(scene.ready([scene.target, scene.fading, other]))
}

@MainActor @Test func closeRecoveryAvoidsUnnecessaryAccessibilityQueries() {
    let scene = CloseScene()
    var reads = 0
    func check() -> Bool { reads += 1; return true }
    for rows in [[scene.target], [scene.fading], [scene.target, scene.fading]] {
        _ = FocusRecovery.readyAfterClose(scene.closed, target: 8, owner: 10, reading: .missing,
                                          rows: rows, hasNoWindows: check())
    }
    #expect(reads == 1)
}
