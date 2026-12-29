import Dispatch
import Testing
import os
@testable import Preview

@Test func dividerWritesDuringDragWithoutWaitingForTheSlowerApp() {
    let gate = DispatchSemaphore(value: 0)
    let started = DispatchSemaphore(value: 0)
    let caughtUp = DispatchSemaphore(value: 0)
    let slowFrames = OSAllocatedUnfairLock(initialState: [[Int]]())
    let slow = DividerWriter(initial: 0) { from, to in
        slowFrames.withLock { $0.append([from, to]) }
        if to == 10 {
            started.signal()
            _ = gate.wait(timeout: .now() + 5)
        } else { caughtUp.signal() }
        return true
    }
    let fastFrames = OSAllocatedUnfairLock(initialState: [Int]())
    let fast = DividerWriter(initial: 0) { _, to in
        fastFrames.withLock { $0.append(to) }
        return true
    }
    slow.submit(10)
    #expect(started.wait(timeout: .now() + 2) == .success)
    for position in [10, 40, 75, 0] {
        slow.submit(position)
        fast.submit(position)
        fast.drain()
    }
    #expect(fastFrames.withLock { $0 } == [10, 40, 75, 0])
    gate.signal()
    // No further pointer event or display callback is needed.
    #expect(caughtUp.wait(timeout: .now() + 2) == .success)
    slow.drain()
    #expect(slowFrames.withLock { $0 } == [[0, 10], [10, 0]])
}

@Test func dividerDropsPendingFramesOnCancellation() {
    let gate = DispatchSemaphore(value: 0)
    let started = DispatchSemaphore(value: 0)
    let frames = OSAllocatedUnfairLock(initialState: [Int]())
    let writer = DividerWriter(initial: 0) { _, to in
        frames.withLock { $0.append(to) }
        started.signal()
        _ = gate.wait(timeout: .now() + 5)
        return true
    }
    writer.submit(1)
    #expect(started.wait(timeout: .now() + 2) == .success)
    writer.submit(2)
    writer.cancel()
    gate.signal()
    writer.drain()
    writer.submit(3)
    writer.drain()
    #expect(frames.withLock { $0 } == [1])
}

@Test func dividerStopsSpeculativeWritesAfterPartialFailure() {
    let frames = OSAllocatedUnfairLock(initialState: [Int]())
    let writer = DividerWriter(initial: 0) { _, to in
        frames.withLock { $0.append(to) }
        return false
    }
    writer.submit(0)
    writer.submit(10)
    writer.drain()
    writer.submit(20)
    writer.drain()
    #expect(frames.withLock { $0 } == [10])
}

@MainActor @Test func dividerSamplesFourTimesPerRefreshWithinBounds() {
    #expect(DividerSampler.interval(refreshRate: 0) == 1.0 / 240)
    #expect(DividerSampler.interval(refreshRate: 120) == 1.0 / 480)
    #expect(DividerSampler.interval(refreshRate: 165) == 1.0 / 660)
    #expect(DividerSampler.interval(refreshRate: 500) == 1.0 / 720)
}
