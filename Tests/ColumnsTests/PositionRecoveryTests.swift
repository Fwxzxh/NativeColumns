import AppKit
import Testing
@testable import Preview

@Test func timeoutCatchesUpWithoutOvershoot() {
    for distance: CGFloat in [1908, -1908] {
        for rate in [60.0, 120, 165] {
            var state = PositionRecovery()
            state.fail(.cannotComplete)
            var position = 0.15
            for _ in 0..<80 {
                let next = state.next(from: position, toward: 1, distance: distance, interval: 1 / rate)
                #expect(next >= position && next <= 1)
                #expect((next - position) * abs(distance) <= 240.001)
                state.acknowledge(slow: false, reached: next == 1)
                position = next
                if position == 1 { break }
            }
            #expect(position == 1 && !state.catchingUp)
        }
    }
}

@Test func onlyTransientErrorsRetryAndBudgetIsBounded() {
    var state = PositionRecovery()
    state.fail(.cannotComplete)
    #expect(state.catchingUp && !state.exhausted)
    state.acknowledge(slow: false, reached: true)
    state.fail(.failure)
    #expect(state.finalAttempt && !state.exhausted)
    #expect(state.next(from: 0.2, toward: 1, distance: 1908, interval: 0.016) == 1)
    state.fail(.cannotComplete)
    #expect(state.exhausted)
    var closed = PositionRecovery()
    closed.fail(.invalidUIElement)
    #expect(closed.exhausted)
}

@Test func slowAcknowledgementRecoversInEitherDirection() {
    var state = PositionRecovery()
    #expect(state.next(from: 0, toward: 1, distance: 1200, interval: 0.016) == 1)
    state.acknowledge(slow: true, reached: true)
    let next = state.next(from: 0.8, toward: 0.1, distance: 1200, interval: 0.016)
    #expect(next < 0.8 && next > 0.1)
    #expect(!state.exhausted)
}

@MainActor @Test func focusWaitsForMotionAndDropsSupersededRequests() async {
    let focus = ArrowFocus()
    focus.setMoving(true)
    var events: [Int] = []
    let first = focus.replace { cancelled in
        events.append(1)
        await focus.waitForPositions()
        if !cancelled() { events.append(2) }
    }
    while events.isEmpty { await Task.yield() }
    let second = focus.replace { cancelled in
        events.append(3)
        await focus.waitForPositions()
        if !cancelled() { events.append(4) }
    }
    await first.value
    while events.count == 1 { await Task.yield() }
    #expect(events == [1,3])
    focus.setMoving(false)
    await second.value
    #expect(events == [1,3,4])
}
