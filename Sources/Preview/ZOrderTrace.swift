import AppKit
import Columns

struct TraceRequest: Codable {
    let id: UUID
    let bundle: String
    let seconds: Int
}

struct TraceReply: Codable {
    struct Event: Codable {
        let time, end: Double
        let window: UInt32
        let operation, reason: String
        let success: Bool?
    }
    let status: String
    var events: [Event] = []
    var dropped = 0
}

// An expiring, single-client capture. No disk writes or additional AX reads
// on the manager's thread, including when a CLI client disappears.
@MainActor final class ZOrderTrace {
    static let shared = ZOrderTrace()
    private var request: TraceRequest?
    private var deadline = 0.0
    private var events = [TraceReply.Event]()
    private var dropped = 0
    private var decisions = [UInt32: String]()
    var managerRunning = false
    private var expiry: DispatchWorkItem?

    private func clear() {
        expiry?.cancel()
        expiry = nil
        request = nil
        events.removeAll()
        decisions.removeAll()
        dropped = 0
    }

    func handle(_ query: TraceRequest) -> TraceReply {
        if query.seconds == 0 {
            guard request?.id == query.id else { return TraceReply(status: "lost") }
            defer { clear() }
            return TraceReply(status: "complete", events: events, dropped: dropped)
        }
        guard (1...300).contains(query.seconds), !query.bundle.isEmpty else { return TraceReply(status: "invalid") }
        if request != nil && CACurrentMediaTime() < deadline { return TraceReply(status: "busy") }
        clear()
        request = query
        deadline = CACurrentMediaTime() + Double(query.seconds) + 2
        let cleanup = DispatchWorkItem { [weak self] in
            if self?.request?.id == query.id { self?.clear() }
        }
        expiry = cleanup
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(query.seconds + 5), execute: cleanup)
        return TraceReply(status: "recording")
    }

    private func append(_ item: TraceReply.Event) {
        if events.count == 1024 { events.removeFirst(); dropped += 1 }
        events.append(item)
    }

    func classified(_ id: UInt32, facts: WindowFacts, decision: Decision) {
        let automatic = managerRunning && facts.bundle == WindowRules.ardia && PasskeyCapture.shared.enabled
        let manual = request?.bundle == facts.bundle && CACurrentMediaTime() < deadline
        guard automatic || manual else { return }
        let scope = WindowRules.scope(for: facts)
        let reason = scope.rawValue + "/" + decision.mode.rawValue
        let now = CACurrentMediaTime()
        let event = TraceReply.Event(time: now, end: now, window: id, operation: "classify", reason: reason, success: nil)
        if automatic {
            PasskeyCapture.shared.record(event)
            if scope == .passkey { PasskeyCapture.shared.trigger(id, reason: "classification") }
        }
        if manual && decisions[id] != reason {
            decisions[id] = reason
            append(event)
        }
    }

    func perform(_ window: Window, _ operation: String, _ reason: String, action: () -> Bool) {
        let start = CACurrentMediaTime()
        let success = action()
        completed(window, operation, reason, start: start, end: CACurrentMediaTime(), success: success)
    }

    func completed(_ window: Window, _ operation: String, _ reason: String,
                   start: Double, end: Double, success: Bool) {
        let bundle = window.app.bundleIdentifier?.lowercased()
        let manual = request != nil && request?.bundle == bundle && end < deadline
        let automatic = managerRunning && bundle == WindowRules.ardia && PasskeyCapture.shared.enabled
        guard manual || automatic else { return }
        let event = TraceReply.Event(time: start, end: end, window: window.id,
                                     operation: operation, reason: reason, success: success)
        if manual { append(event) }
        if automatic { PasskeyCapture.shared.record(event) }
    }
}
