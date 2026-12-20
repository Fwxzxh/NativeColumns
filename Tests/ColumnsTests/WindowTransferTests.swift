import Dispatch
import Testing
@testable import Preview

@MainActor private final class TransferProbe {
    var pending: [DeferredWork.Action] = []
    var exited = false
    var arrived = false
    var checks = 0
    var outcomes: [WindowTransfer.Outcome] = []
    lazy var transfer = WindowTransfer(retry: DeferredWork { [unowned self] delay, action in
        #expect(delay == .milliseconds(80))
        pending.append(action)
        return DispatchWorkItem {}
    })

    func start() {
        transfer.confirm(terminated: { self.exited }, arrived: {
            self.checks += 1
            return self.arrived
        }) { outcome, count in
            #expect(count == self.checks)
            self.outcomes.append(outcome)
        }
    }

    func tick() throws {
        let action = try #require(pending.first)
        pending.removeFirst()
        action()
    }
}

@MainActor @Test func transferConfirmsImmediatelyOrOnLastCheck() throws {
    for delay in [0, 12] {
        let probe = TransferProbe()
        probe.arrived = delay == 0
        probe.start()
        for i in 0..<delay {
            #expect(probe.outcomes.isEmpty)
            probe.arrived = i == delay - 1
            try probe.tick()
        }
        #expect(probe.outcomes == [.confirmed])
        #expect(probe.checks == delay + 1)
        #expect(probe.pending.isEmpty)
    }
}

@MainActor @Test func transferStopsAfterThirteenMissingObservations() throws {
    let probe = TransferProbe()
    probe.start()
    for _ in 0..<12 { try probe.tick() }
    #expect(probe.outcomes == [.destinationUnconfirmed])
    #expect(probe.checks == 13)
    #expect(probe.pending.isEmpty)
}

@MainActor @Test func transferDoesNotCheckDestinationAfterOwnerExits() throws {
    let probe = TransferProbe()
    probe.start()
    probe.exited = true
    probe.arrived = true
    try probe.tick()
    #expect(probe.outcomes == [.appExited])
    #expect(probe.checks == 1)
    #expect(probe.pending.isEmpty)
}
