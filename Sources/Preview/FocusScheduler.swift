import Dispatch

@MainActor
final class FocusScheduler {
    enum Decision { case retry, stop }
    enum Recovery { case spaceReturn, windowClosed }

    private let change: DeferredWork
    private let recovery: DeferredWork
    private let firstWindow: DeferredWork
    private var expected: (id: UInt32, deadline: Double)?

    init(change: DeferredWork = DeferredWork(), recovery: DeferredWork = DeferredWork(),
         firstWindow: DeferredWork = DeferredWork()) {
        self.change = change
        self.recovery = recovery
        self.firstWindow = firstWindow
    }

    var changePending: Bool { change.isPending }
    var recoveryPending: Bool { recovery.isPending }

    func cancelChange() {
        change.cancel()
        expected = nil
    }

    func cancelRecovery() { recovery.cancel() }
    func cancelFirstWindow() { firstWindow.cancel() }

    func cancelAll() {
        cancelChange()
        cancelRecovery()
        cancelFirstWindow()
    }

    func expect(_ id: UInt32, now: Double) {
        expected = (id, now + 0.20)
    }

    // Avoid AX reads unless a recent activation can explain this notification.
    func confirmed(now: Double, sameSpace: @autoclosure () -> Bool,
                   focused: @autoclosure () -> UInt32?) -> Bool {
        defer { expected = nil }
        guard let expected, now < expected.deadline, sameSpace() else { return false }
        return focused() == expected.id
    }

    func changed(after delay: Int, hasLayouts: Bool, _ action: @escaping DeferredWork.Action) {
        guard hasLayouts else { change.cancel(); return }
        change.schedule(after: .milliseconds(delay), action)
    }

    func recover(_ reason: Recovery, _ check: @escaping () -> Decision) {
        let delays = reason == .spaceReturn ? [40, 140, 320, 320, 320] : [0, 90, 90, 90]
        recovery.poll(delaysMS: delays[...]) { check() == .retry }
    }

    func awaitFirstWindow(_ check: @escaping () -> Decision) {
        firstWindow.poll(delaysMS: [32, 32, 32, 40, 40, 48, 48, 48, 48, 48, 48, 60, 90, 140, 220, 280]) {
            check() == .retry
        }
    }
}
