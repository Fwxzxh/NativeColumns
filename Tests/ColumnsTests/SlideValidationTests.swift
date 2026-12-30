import Testing
@testable import Preview

@Test func slideChecksEachWindowOncePerIntervalAndAlwaysBeforeFinalMove() {
    var validation = SlideValidation()
    var calls = 0
    func check(_ id: UInt32, _ now: Double, final: Bool = false, live: Bool = true) -> Bool {
        validation.permits(id, now: now, final: final) {
            calls += 1
            return live
        }
    }
    for tick in 0..<6 {
        for id: UInt32 in [1, 2] { #expect(check(id, Double(tick) / 165)) }
    }
    #expect(calls == 2)
    #expect(check(1, 0.037))
    #expect(!check(1, 0.038, final: true, live: false))
    #expect(!check(1, 0.039, live: false))
    #expect(calls == 5)
}

@MainActor @Test func slideInvalidationForcesRevalidation() {
    var validation = SlideValidation()
    let accepted = validation.permits(1, now: 0, final: false) { true }
    #expect(accepted)
    validation = SlideValidation()
    let moved = validation.permits(1, now: 0.001, final: false) { false }
    #expect(!moved)
}

@MainActor @Test func latestArrowReplacesPendingFocusBeforeActivation() async {
    let focus = ArrowFocus()
    var visits = [Int]()
    let first = focus.replace { _ in visits.append(1) }
    let second = focus.replace { _ in visits.append(2) }
    await first.value
    await second.value
    #expect(visits == [2])
}

@MainActor @Test func cancelledFocusInvalidatesAlreadyDispatchedWork() async {
    let focus = ArrowFocus()
    var stale: (@Sendable () -> Bool)?
    let first = focus.replace { cancelled in stale = cancelled }
    await first.value
    #expect(stale?() == false)
    focus.cancel()
    #expect(stale?() == true)
    let next = focus.replace { cancelled in
        #expect(!cancelled())
        #expect(stale?() == true)
    }
    await next.value
}
