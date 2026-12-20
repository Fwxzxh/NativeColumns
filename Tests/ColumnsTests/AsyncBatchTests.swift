import Columns
import Dispatch
import Testing

@MainActor @Test func slowProcessDoesNotBlockOtherWindowsOrReplayOldPositions() {
    let batch = AsyncBatch<Int, Int>()
    let gate = DispatchSemaphore(value: 0)
    let fast = DispatchSemaphore(value: 0)
    let skipped = batch.submit([10,11,20], pid: { Int32($0 / 10) }) { value in
        if value == 10 { _ = gate.wait(timeout: .now() + 5) }
        if value == 20 { fast.signal() }
        return value
    }
    #expect(skipped == 0)
    #expect(fast.wait(timeout: .now() + 2) == .success)
    var ready = [(Int,Int)]()
    let deadline = DispatchTime.now() + 1
    while ready.isEmpty && DispatchTime.now() < deadline { ready = batch.collect() }
    #expect(ready.map { $0.1 } == [20])
    #expect(!batch.isEmpty)
    #expect(batch.hasUnfinishedWork)
    let busy = batch.submit([12,13,21], pid: { Int32($0 / 10) }) { $0 }
    #expect(busy == 2)
    gate.signal()
    let rest = batch.collect(wait: true).map { $0.1 }
    #expect(rest.filter { $0 < 20 } == [10,11])
    #expect(rest.contains(21))
    #expect(batch.isEmpty)
    #expect(!batch.hasUnfinishedWork)
    _ = batch.submit([19], pid: { _ in 1 }) { $0 }
    let completed = DispatchTime.now() + 2
    while batch.hasUnfinishedWork && DispatchTime.now() < completed {}
    #expect(!batch.hasUnfinishedWork)
    #expect(!batch.isEmpty)
    #expect(batch.collect(wait: true).map { $0.1 } == [19])
    #expect(batch.collect().isEmpty)
}

@Test func asyncAccountingSeparatesDeferredPositionsFromSkippedTicks() {
    var log = MotionTelemetry()
    log.beginTransition()
    log.beginFrame(parallel: true, asynchronous: true)
    log.deferredPositions = 3
    log.endFrame(start: 0, end: 0.001, target: 0.006, interval: 0.006, skipped: false)
    log.beginFrame()
    log.endFrame(start: 1, end: 1.001, target: 1.006, interval: 0.006, skipped: false)
    let report = MotionTelemetry.Summary(log.frames)
    #expect(report.asyncFrames == 1)
    #expect(report.deferredPositions == 3)
    #expect(report.skipped == 0)
}
