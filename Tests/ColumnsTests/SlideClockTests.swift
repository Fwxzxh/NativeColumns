import Testing
@testable import Preview

@Test func firstFrameUsesOneDisplayIntervalAndKeepsTheOrigin() throws {
    for rate in [60, 120, 165] {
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

@Test func unarmedAndLateStartUseDisplayTimestamp() {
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

@Test func bridgeAdvancesOnceWithoutReplacingTheFirstDisplayCallback() {
    for rate in [60, 120, 165] {
        let interval = 1 / Double(rate)
        var clock = SlideClock()
        clock.arm(event: 1, framesPerSecond: rate)
        _ = clock.start(event: 1, now: 2, duration: 0.25)
        #expect(clock.bridge(at: 2 + interval) == 2 * interval)
        #expect(clock.bridge(at: 2 + 1.5 * interval) == nil)
        #expect(clock.isFirstCallback)
        #expect(clock.sample(timestamp: 2, target: 2 + 1.5 * interval) == 2 * interval)
        #expect(!clock.isFirstCallback)
        #expect(clock.sample(timestamp: 2.1, target: 2.125) == 0.125)
    }
}

@Test func displayCallbackOrNewDestinationSupersedesBridge() {
    var clock = SlideClock()
    clock.arm(event: 1, framesPerSecond: 60)
    _ = clock.start(event: 1, now: 2, duration: 0.25)
    _ = clock.sample(timestamp: 2, target: 2.016)
    #expect(clock.bridge(at: 2.020) == nil)
    clock = SlideClock()
    #expect(clock.bridge(at: 2.020) == nil)
}

@Test func bridgeRejectsEarlyLateAndFinalSamples() {
    for (delay, duration) in [(0.005, 0.25), (0.040, 0.25), (0.020, 0.030)] {
        var clock = SlideClock()
        clock.arm(event: 1, framesPerSecond: 60)
        _ = clock.start(event: 1, now: 2, duration: duration)
        #expect(clock.bridge(at: 2 + delay) == nil)
        #expect(clock.sample(timestamp: 2, target: 2.020) < 0.021)
    }
}
