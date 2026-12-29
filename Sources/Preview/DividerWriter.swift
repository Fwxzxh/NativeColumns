import Dispatch
import os

/// One stream per app. A busy writer picks up the latest target immediately
/// after completing the current one, without waiting for another display tick.
final class DividerWriter<Value: Sendable & Equatable>: Sendable {
    private struct State: Sendable {
        var applied: Value
        var latest: Value
        var running = false
        var stopped = false
    }

    private let state: OSAllocatedUnfairLock<State>
    private let group = DispatchGroup()
    private let write: @Sendable (Value, Value) -> Bool

    init(initial: Value, write: @escaping @Sendable (Value, Value) -> Bool) {
        state = OSAllocatedUnfairLock(initialState: State(applied: initial, latest: initial))
        self.write = write
    }

    func submit(_ value: Value) {
        let start = state.withLock { s in
            guard !s.stopped else { return false }
            // Even a reversal to the applied frame must replace a pending target.
            s.latest = value
            guard !s.running, s.applied != value else { return false }
            s.running = true
            group.enter()
            return true
        }
        guard start else { return }
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            defer { group.leave() }
            while let (from, to) = next() {
                let ok = write(from, to)
                state.withLock { s in
                    if ok { s.applied = to }
                    else { s.stopped = true }
                }
            }
        }
    }

    private func next() -> (Value, Value)? {
        state.withLock { s in
            guard !s.stopped, s.latest != s.applied else {
                s.running = false
                return nil
            }
            return (s.applied, s.latest)
        }
    }

    func cancel() { state.withLock { $0.stopped = true } }
    func drain() { group.wait() }
}
