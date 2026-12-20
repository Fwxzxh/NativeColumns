import Foundation
import Testing
@testable import Preview

@MainActor @Test func measuredStagesAreIndependentAndExcludeDisabledCalls() throws {
    let stats = Performance()
    var calls = 0
    let result = stats.measure(.scan, enabled: false) { calls += 1; return 42 }
    #expect(result == 42)
    #expect(calls == 1)
    let missing: String? = stats.measure(.tabTitleRead) { nil }
    #expect(missing == nil)
    _ = stats.measure(.focusRead) { 7 }
    _ = stats.measure(.focusRead) { 8 }
    let summary = stats.stageSummary
    #expect(summary["scan"]?["count"] == 0)
    #expect(summary["focusRead"]?["count"] == 2)
    #expect(summary["tabTitleRead"]?["count"] == 1)
    #expect(try #require(summary["focusRead"]?["p95"]) >= 0)
    #expect(JSONSerialization.isValidJSONObject(summary))
}

@MainActor @Test func firstFrameSeparatesIdleAndRetargetAndUsesFirstWrite() throws {
    var frames = FirstFrameTelemetry()
    for reused in [false, true] {
        frames.ready(event: 1, reused: reused, at: 1.125)
        frames.handlerEnded(event: 1, at: 1.25)
        frames.tick(at: 1.5)
        frames.tick(at: 1.625)
        frames.wrote(at: reused ? 1.75 : 2)
        frames.wrote(at: 3)
    }
    let idle = try #require(frames.summary["idle"])
    #expect(idle.values.allSatisfy { $0["count"] == 1 })
    #expect(idle["eventToReady"]?["median"] == 125)
    #expect(idle["readyToHandlerEnd"]?["median"] == 125)
    #expect(idle["handlerEndToTick"]?["median"] == 250)
    #expect(idle["tickToWrite"]?["median"] == 500)
    #expect(idle["eventToWrite"]?["median"] == 1000)
    #expect(frames.summary["retarget"]?["eventToWrite"]?["median"] == 750)
    #expect(JSONSerialization.isValidJSONObject(frames.summary))
}

@MainActor @Test func firstFrameDropsIncompleteOrInvalidTransitions() {
    let stats = Performance()
    for event in 1...5 {
        stats.begin(1)
        stats.firstFrame.ready(event: 1, reused: false, at: 2)
        stats.firstFrame.handlerEnded(event: event == 1 ? 0 : 1, at: 3)
        if event != 2 { stats.firstFrame.tick(at: 4) }
        if event == 3 { stats.abort() }
        if event == 4 { stats.begin(2) }
        stats.moved(at: event == 5 ? 3 : 5)
    }
    #expect(stats.firstFrame.summary["idle"]?["eventToWrite"]?["count"] == 0)
}
