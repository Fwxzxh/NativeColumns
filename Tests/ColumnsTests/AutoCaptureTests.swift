import Testing
import Foundation
import QuartzCore
import Columns
@testable import Preview

@MainActor @Test func automaticCaptureKeepsContextAndClearsPendingSamples() async throws {
    let suite = "test.passkey." + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let capture = PasskeyCapture(defaults: defaults)
    #expect(capture.enabled)
    let now = CACurrentMediaTime()
    for delay in [4.0, 2.0] {
        capture.record(.init(time: now - delay, end: now - delay, window: 5,
                             operation: "AXRaise", reason: "reconcile", success: true))
    }
    let order = ZOrder(bundle: WindowRules.ardia, rows: [(6,0,CGRect(x:0,y:0,width:480,height:570))], previous: [])
    let initial = AgentCLI.Observation(time: now, spaceNumber: 1, active: true,
                                      focus: "window", focused: 6, order: order)
    capture.trigger(6, reason: "size", initial: initial)
    capture.trigger(6, reason: "classification")
    let report = capture.handle(.show)
    #expect(report.captures.count == 1)
    #expect(report.captures.first?.manager.count == 1)
    #expect(report.captures.first?.observations.first?.focused == 6)
    for id: UInt32 in 7...10 { capture.trigger(id, reason: "classification") }
    #expect(capture.handle(.show).captures.map(\.window) == [8,9,10])
    #expect(capture.handle(.clear).captures.isEmpty)
    await Task.yield()
    #expect(capture.handle(.show).captures.isEmpty)
    #expect(!capture.handle(.off).enabled)
    capture.trigger(11, reason: "size", initial: initial)
    #expect(capture.handle(.show).captures.isEmpty)
    #expect(!PasskeyCapture(defaults: defaults).enabled)
}
