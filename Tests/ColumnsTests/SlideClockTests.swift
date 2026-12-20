import Testing
@testable import Preview

@Test func firstFrameUsesOneDisplayIntervalAndKeepsTheOrigin() throws {
    for rate in [60, 120] {
        var clock = SlideClock()
        clock.arm(event: 1, framesPerSecond: rate)
        #expect(clock.start(event: 0, now: 2, duration: 0.25) == nil)
        let initial = clock.start(event: 1, now: 2, duration: 0.25)
        let first = try #require(initial)
        #expect(first == 1 / Double(rate))
        #expect(clock.start(event: 1, now: 2, duration: 0.25) == nil)
        #expect(clock.isFirstCallback)
        #expect(clock.sample(timestamp: 1.99, target: 2.001) == first)
        #expect(!clock.isFirstCallback)
        #expect(clock.sample(timestamp: 2.1, target: 2.125) == 0.125)
    }
}

@Test func retargetAndLateStartUseDisplayTimestamp() {
    var clock = SlideClock()
    #expect(clock.start(event: 1, now: 2, duration: 0.25) == nil)
    #expect(clock.sample(timestamp: 2, target: 2.125) == 0.125)
    clock = SlideClock()
    clock.arm(event: 2, framesPerSecond: 60)
    #expect(clock.sample(timestamp: 3, target: 3.125) == 0.125)
    #expect(clock.start(event: 2, now: 3.2, duration: 0.25) == nil)
}

@Test func invalidRateAndShortMotionWaitForDisplay() {
    var clock = SlideClock()
    clock.arm(event: 1, framesPerSecond: 0)
    #expect(!clock.isArmed)
    clock.arm(event: 1, framesPerSecond: 60)
    #expect(clock.start(event: 1, now: 2, duration: 0.01) == nil)
}

@Test func immediateWorkerCompletionCanPrecedeFirstDisplayCallback() {
    var frames = FirstFrameTelemetry()
    frames.ready(event: 1, reused: false, at: 1.125)
    frames.handlerEnded(event: 1, at: 1.25)
    frames.tick(at: 1.25, immediate: true)
    frames.tick(at: 1.75)
    frames.wrote(at: 1.5)
    #expect(frames.immediateWrites == 1)
    #expect(frames.summary["idle"]?["eventToWrite"]?["median"] == 500)
    #expect(frames.summary["idle"]?["tickToWrite"]?["median"] == 250)
}
