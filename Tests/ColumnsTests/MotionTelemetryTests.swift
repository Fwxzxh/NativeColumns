import Columns
import Foundation
import Testing

@Test func frameAccountingSeparatesMissesSkipsAndWriteFailures() throws {
    var log = MotionTelemetry()
    log.beginTransition()
    log.beginFrame()
    log.record(.init(bundle: "mail", operation: "position", ms: 16, success: true))
    log.record(.init(bundle: "mail", operation: "size", ms: 1, success: false))
    log.record(.init(bundle: "chat", operation: "position", ms: 2, success: true))
    log.endFrame(start: 0, end: 0.020, target: 0.010, interval: 0.010, skipped: false)
    log.beginFrame()
    log.endFrame(start: 0.035, end: 0.035, target: 0.040, interval: 0.010, skipped: true)
    log.beginTransition()
    log.beginFrame()
    log.endFrame(start: 100, end: 100.002, target: 100.010, interval: 0.010, skipped: false)
    let frames = log.frames
    #expect(frames[1].writes.isEmpty)
    #expect(frames[2].sincePreviousMs == nil)
    let report = MotionTelemetry.Summary(frames)
    #expect(report.missedEstimate == 2)
    #expect(report.skipped == 1)
    #expect(report.late == 1)
    #expect(report.workMs.count == 2)
    #expect(report.lateMs.max == 10)
    let mail = try #require(report.apps["mail"])
    #expect(mail.writeMs.p95 == 16)
    #expect(mail.totalMs == 17)
    #expect(mail.failures == 1)
    #expect(mail.positions == 1 && mail.sizes == 1)
    #expect(report.apps["chat"]?.writeMs.median == 2)
    let data = try JSONEncoder().encode(frames)
    #expect(try JSONDecoder().decode([MotionTelemetry.Frame].self, from: data).count == 3)
}

@Test func telemetryRetainsOnlyNewestFramesInOrder() {
    var log = MotionTelemetry()
    log.beginTransition()
    for i in 0..<600 {
        log.beginFrame()
        if i == 0 { log.record(.init(bundle: "old", operation: "position", ms: 1, success: true)) }
        log.endFrame(start: Double(i), end: Double(i), target: Double(i+1), interval: 1, skipped: false)
    }
    #expect(log.frames.map(\.sequence) == Array(345...600))
    #expect(MotionTelemetry.Summary(log.frames).apps.isEmpty)
}

@Test func columnGapDistinguishesOverlapFromPinnedEdges() {
    let area = CGRect(x: 0, y: 0, width: 1200, height: 800)
    let left = CGRect(x: 12, y: 0, width: 580, height: 800)
    func gap(_ x: CGFloat) -> Double? {
        MotionTelemetry.gap(left: left, right: CGRect(x: x, y: 40, width: 580, height: 760), area: area)
    }
    #expect(gap(608) == 16)
    #expect(gap(580) == -12)
    #expect(gap(1195) == nil)
}

@Test func parallelTelemetryDistinguishesMixedHistory() throws {
    var log = MotionTelemetry()
    for mode in [false, true] {
        log.beginTransition()
        log.beginFrame(parallel: mode)
        log.endFrame(start: 0, end: 0.001, target: 0.006, interval: 0.006, skipped: false)
    }
    let decoded = try JSONDecoder().decode([MotionTelemetry.Frame].self, from: JSONEncoder().encode(log.frames))
    #expect(MotionTelemetry.Summary(decoded).parallelFrames == 1)
    #expect(decoded.map(\.parallel) == [false, true])
}
