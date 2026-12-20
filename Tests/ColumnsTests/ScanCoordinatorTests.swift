import Columns
import Dispatch
import Foundation
import Testing
@testable import Preview

@MainActor private final class ScanProbe {
    let members = (1...3).map { SavedWindow(space: 4, id: UInt32($0), pid: 1, launch: .distantPast, frame: .zero) }
    var journal = Journal()
    var space: UInt64 = 4
    var delays: [DispatchTimeInterval] = []
    var actions: [DeferredWork.Action] = []
    var resumed: [ScanCoordinator.Resume] = []
    var attempts: [Int] = []
    lazy var scans = ScanCoordinator(followUp: work(), currentID: { [unowned self] in space })
    lazy var layout = work()

    init() {
        var strip = Strip()
        strip.update(windows: [1, 2, 3], focused: 1)
        for member in members { journal.remember(member) }
        journal.capture(strip, in: 4)
    }

    private func work() -> DeferredWork {
        DeferredWork { [unowned self] delay, action in
            delays.append(delay)
            actions.append(action)
            return DispatchWorkItem {}
        }
    }

    func wait(at time: Double, command: Command? = nil, floating: [UInt32] = [], complete: Bool = false) -> Bool {
        scans.shouldWait(space: 4, layout: nil, journal: journal, live: complete ? members : [members[0]],
                         floating: floating, sameDesktop: false, command: command, now: time, existing: { nil }) {
            [unowned self] in resumed.append($0)
        }
    }

    func fire() throws {
        let action = try #require(actions.first)
        actions.removeFirst()
        action()
    }

    func retry(pending: Bool = true, command: Command? = nil, attempt: Int = 0) {
        scans.retryIfPending(pending, command: command, attempt: attempt, on: layout) { [unowned self] in attempts.append($0) }
    }
}

@MainActor @Test func scanWaitsForSavedLayoutThenReconcilesLateWindows() throws {
    let probe = ScanProbe()
    #expect(probe.wait(at: 0, command: .tile))
    try probe.fire()
    #expect(probe.resumed == [.syncNavigation])
    #expect(!probe.wait(at: 0.65, command: .tile))
    #expect(probe.scans.isPending)
    try probe.fire()
    #expect(probe.delays == [.milliseconds(210), .milliseconds(1500)])
    #expect(probe.resumed == [.syncNavigation, .reconcile])
    var strip = Strip()
    strip.update(windows: [1], focused: 1)
    probe.scans.reinsert(in: &strip, space: 4, live: probe.members, now: 3)
    #expect(strip.order == [1, 2, 3])
}

@MainActor @Test func scanDropsObsoleteCallbacksAfterCompleteScanOrSpaceChange() throws {
    let probe = ScanProbe()
    #expect(probe.wait(at: 0))
    #expect(!probe.wait(at: 0.1, complete: true))
    #expect(!probe.scans.isPending)
    try probe.fire()
    #expect(probe.wait(at: 1))
    probe.space = 5
    try probe.fire()
    #expect(probe.resumed.isEmpty)
    probe.space = 4
    probe.scans.spaceChanged()
    #expect(probe.wait(at: 2))
    try probe.fire()
    #expect(probe.resumed == [.reconcile])
}

@MainActor @Test func scanExcludesManualAndRuleBasedFloatingWindows() {
    let probe = ScanProbe()
    probe.journal.exceptions = [probe.members[1]]
    #expect(!probe.wait(at: 0, floating: [3]))
    #expect(probe.delays.isEmpty)
}

@MainActor @Test func pendingScanRetriesAreBoundedAndResetAfterCompletion() throws {
    let probe = ScanProbe()
    for _ in 0..<3 {
        probe.retry()
        try probe.fire()
    }
    probe.retry()
    #expect(probe.attempts == [1, 2, 3])
    #expect(probe.delays == Array(repeating: .milliseconds(400), count: 3))
    probe.retry(pending: false)
    probe.retry()
    try probe.fire()
    #expect(probe.attempts.last == 1)
}

@MainActor @Test func explicitTileRetryYieldsToNewerLayoutWork() throws {
    let probe = ScanProbe()
    probe.retry(command: .tile, attempt: 2)
    probe.layout.schedule(after: .milliseconds(0)) { probe.attempts.append(0) }
    try probe.fire()
    try probe.fire()
    probe.retry(command: .tile, attempt: 3)
    #expect(probe.attempts == [0])
    #expect(!probe.layout.isPending)
}

@MainActor @Test func settledScanReflowsImmediatelyAfterConfirmedClosure() {
    let probe = ScanProbe()
    var layout = Strip()
    layout.update(windows: [1, 2], focused: 1)
    let waiting = probe.scans.shouldWait(space: 4, layout: layout, journal: probe.journal,
                                         live: [probe.members[0]], floating: [], sameDesktop: true,
                                         command: nil, now: 0, existing: { [1, 3] }) { _ in
        Issue.record("A confirmed closure should not schedule another scan")
    }
    #expect(!waiting)
    #expect(probe.delays.isEmpty)
}
