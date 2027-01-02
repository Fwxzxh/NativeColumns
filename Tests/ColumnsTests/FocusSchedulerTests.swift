import Dispatch
import Testing
@testable import Preview

@MainActor private final class FocusQueue {
    var delays: [DispatchTimeInterval] = []
    var actions: [DeferredWork.Action] = []
    func work() -> DeferredWork {
        DeferredWork { [unowned self] delay, action in
            delays.append(delay)
            actions.append(action)
            return DispatchWorkItem {}
        }
    }
    func runNext() throws {
        let action = try #require(actions.first)
        actions.removeFirst()
        action()
    }
}

@MainActor @Test func focusRecoveryUsesSeparateRetryIntervals() throws {
    for reason in [FocusScheduler.Recovery.spaceReturn, .windowClosed] {
        let queue = FocusQueue()
        let scheduler = FocusScheduler(recovery: queue.work())
        scheduler.recover(reason) { .retry }
        let expected = reason == .spaceReturn ? [40, 140, 320, 320, 320] : [0, 90, 90, 90]
        for _ in expected { try queue.runNext() }
        #expect(queue.delays == expected.map(DispatchTimeInterval.milliseconds))
        #expect(!scheduler.recoveryPending)
    }
}

@MainActor @Test func supersededRecoveryCannotReplaceNewerFocusRequest() throws {
    let queue = FocusQueue()
    let scheduler = FocusScheduler(recovery: queue.work())
    scheduler.recover(.spaceReturn) { Issue.record("Obsolete recovery ran"); return .retry }
    scheduler.recover(.windowClosed) { .stop }
    try queue.runNext()
    #expect(scheduler.recoveryPending)
    try queue.runNext()
    #expect(!scheduler.recoveryPending)
    #expect(queue.actions.isEmpty)
}

@MainActor @Test func changingSpaceCancelsEveryFocusTask() throws {
    let queue = FocusQueue()
    let scheduler = FocusScheduler(change: queue.work(), recovery: queue.work(), firstWindow: queue.work())
    scheduler.expect(7, now: 1)
    scheduler.changed(after: 24, hasLayouts: true) { Issue.record("Stale focus event") }
    scheduler.recover(.windowClosed) { Issue.record("Stale recovery"); return .stop }
    scheduler.awaitFirstWindow { Issue.record("Stale poll"); return .stop }
    scheduler.cancelAll()
    for _ in 0..<3 { try queue.runNext() }
    #expect(!scheduler.changePending && !scheduler.recoveryPending)
    #expect(!scheduler.confirmed(now: 1.1, sameSpace: true, focused: 7))
}

@MainActor @Test func focusConfirmationIsLazyAndSingleUse() {
    let scheduler = FocusScheduler()
    var reads = 0
    func read() -> UInt32 { reads += 1; return 7 }
    func confirm(_ now: Double, sameSpace: Bool = true) -> Bool {
        scheduler.confirmed(now: now, sameSpace: sameSpace, focused: read())
    }
    scheduler.expect(7, now: 1)
    #expect(confirm(1.1))
    #expect(!confirm(1.1))
    scheduler.expect(7, now: 1)
    #expect(!confirm(1.2))
    scheduler.expect(7, now: 1)
    #expect(!confirm(1.1, sameSpace: false))
    #expect(reads == 1)
}

@MainActor @Test func firstWindowPollCannotRescheduleOverNewActivation() throws {
    let queue = FocusQueue()
    let scheduler = FocusScheduler(firstWindow: queue.work())
    var newChecks = 0
    scheduler.awaitFirstWindow {
        scheduler.awaitFirstWindow { newChecks += 1; return .stop }
        return .retry
    }
    try queue.runNext()
    try queue.runNext()
    #expect(newChecks == 1)
    #expect(queue.actions.isEmpty)
}

@MainActor @Test func cancellationInsideFocusCheckPreventsAnotherRetry() throws {
    let queue = FocusQueue()
    let scheduler = FocusScheduler(firstWindow: queue.work())
    scheduler.awaitFirstWindow {
        scheduler.cancelFirstWindow()
        return .retry
    }
    try queue.runNext()
    #expect(queue.actions.isEmpty)
}
